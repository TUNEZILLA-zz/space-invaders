local SpaceInvadersGame = {}
SpaceInvadersGame.__index = SpaceInvadersGame

local function aabbOverlap(a, b)
    return a.x < b.x + b.w
        and a.x + a.w > b.x
        and a.y < b.y + b.h
        and a.y + a.h > b.y
end

local function makeToneSource(freqStart, freqEnd, duration, volume)
    local sampleRate = 44100
    local sampleCount = math.max(1, math.floor(duration * sampleRate))
    local soundData = love.sound.newSoundData(sampleCount, sampleRate, 16, 1)
    for i = 0, sampleCount - 1 do
        local t = i / sampleRate
        local lerp = i / sampleCount
        local freq = freqStart + (freqEnd - freqStart) * lerp
        local phase = math.sin(2 * math.pi * freq * t) >= 0 and 1 or -1
        local env = 1 - lerp
        soundData:setSample(i, phase * volume * env)
    end
    return love.audio.newSource(soundData, "static")
end

local function makeNoiseSource(duration, volume)
    local sampleRate = 44100
    local sampleCount = math.max(1, math.floor(duration * sampleRate))
    local soundData = love.sound.newSoundData(sampleCount, sampleRate, 16, 1)
    for i = 0, sampleCount - 1 do
        local lerp = i / sampleCount
        local env = (1 - lerp) * (1 - lerp)
        local noise = love.math.random() * 2 - 1
        soundData:setSample(i, noise * volume * env)
    end
    return love.audio.newSource(soundData, "static")
end

function SpaceInvadersGame.new()
    local self = setmetatable({}, SpaceInvadersGame)

    self.baseWidth = 960
    self.baseHeight = 720

    self.playerSpeed = 360
    self.playerBulletSpeed = 560
    self.enemyBulletSpeed = 220

    self.invaderRows = 5
    self.invaderCols = 10
    self.invaderW = 38
    self.invaderH = 24
    self.invaderGapX = 18
    self.invaderGapY = 18
    self.invaderDropDistance = 20
    self.invaderBaseSpeed = 52

    self.enemyShootTimer = 0
    self.enemyShootInterval = 1.0

    self.state = "title"
    self.score = 0
    self.highScore = 0
    self.lives = 3
    self.level = 1
    self.flashTimer = 0
    self.titlePulse = 0
    self.particles = {}
    self.shakeTime = 0
    self.shakeMagnitude = 0
    self.shakeX = 0
    self.shakeY = 0
    self.ufo = nil
    self.ufoSpawnTimer = love.math.random(9, 14)
    self.sfx = {}
    self.activeSounds = {}
    self.audioEnabled = true
    self:setupAudio()

    self:resetRound()
    self:updateScale()
    return self
end

function SpaceInvadersGame:setupAudio()
    local ok = pcall(function()
        self.sfx.shoot = makeToneSource(980, 700, 0.08, 0.24)
        self.sfx.enemyShoot = makeToneSource(330, 220, 0.10, 0.20)
        self.sfx.invaderHit = makeToneSource(260, 520, 0.09, 0.18)
        self.sfx.ufoSpawn = makeToneSource(400, 440, 0.20, 0.12)
        self.sfx.ufoHit = makeNoiseSource(0.18, 0.26)
        self.sfx.playerHit = makeNoiseSource(0.25, 0.32)
        self.sfx.gameOver = makeToneSource(280, 110, 0.38, 0.24)
    end)
    self.audioEnabled = ok
end

function SpaceInvadersGame:playSfx(name, pitchVariance)
    if not self.audioEnabled then
        return
    end
    local src = self.sfx[name]
    if not src then
        return
    end
    local clone = src:clone()
    if pitchVariance and pitchVariance > 0 then
        clone:setPitch(1 + love.math.random(-100, 100) * 0.01 * pitchVariance)
    end
    clone:play()
    table.insert(self.activeSounds, clone)
end

function SpaceInvadersGame:updateAudio()
    for i = #self.activeSounds, 1, -1 do
        if not self.activeSounds[i]:isPlaying() then
            table.remove(self.activeSounds, i)
        end
    end
end

function SpaceInvadersGame:resetRound()
    self.player = {
        x = self.baseWidth * 0.5 - 24,
        y = self.baseHeight - 70,
        w = 48,
        h = 24,
        shootCooldown = 0,
        shootDelay = 0.2,
    }

    self.playerBullets = {}
    self.enemyBullets = {}
    self.invaders = {}

    local totalWidth = self.invaderCols * self.invaderW + (self.invaderCols - 1) * self.invaderGapX
    local startX = math.floor((self.baseWidth - totalWidth) * 0.5)
    local startY = 80

    for row = 1, self.invaderRows do
        for col = 1, self.invaderCols do
            local x = startX + (col - 1) * (self.invaderW + self.invaderGapX)
            local y = startY + (row - 1) * (self.invaderH + self.invaderGapY)
            local points = (self.invaderRows - row + 1) * 10
            local kind = (row <= 2 and "ufo") or (row <= 3 and "squid") or "bug"
            table.insert(self.invaders, {
                x = x,
                y = y,
                w = self.invaderW,
                h = self.invaderH,
                points = points,
                kind = kind,
            })
        end
    end

    self.invaderDirection = 1
    self.invaderSpeed = self.invaderBaseSpeed + (self.level - 1) * 10
    self.enemyShootTimer = self.enemyShootInterval
    self.ufo = nil
    self.ufoSpawnTimer = love.math.random(7, 12)

    self.shields = {
        { x = 160, y = self.baseHeight - 180, w = 120, h = 55, hp = 9, maxHp = 9 },
        { x = 420, y = self.baseHeight - 180, w = 120, h = 55, hp = 9, maxHp = 9 },
        { x = 680, y = self.baseHeight - 180, w = 120, h = 55, hp = 9, maxHp = 9 },
    }
end

function SpaceInvadersGame:triggerShake(duration, magnitude)
    self.shakeTime = math.max(self.shakeTime, duration)
    self.shakeMagnitude = math.max(self.shakeMagnitude, magnitude)
end

function SpaceInvadersGame:spawnExplosion(x, y, count, color)
    for _ = 1, count do
        local angle = love.math.random() * math.pi * 2
        local speed = love.math.random(90, 220)
        table.insert(self.particles, {
            x = x,
            y = y,
            vx = math.cos(angle) * speed,
            vy = math.sin(angle) * speed,
            life = love.math.random() * 0.25 + 0.2,
            size = love.math.random() * 3 + 2,
            r = color[1],
            g = color[2],
            b = color[3],
            a = 1,
        })
    end
end

function SpaceInvadersGame:updateParticles(dt)
    for i = #self.particles, 1, -1 do
        local p = self.particles[i]
        p.life = p.life - dt
        if p.life <= 0 then
            table.remove(self.particles, i)
        else
            p.vy = p.vy + 420 * dt
            p.x = p.x + p.vx * dt
            p.y = p.y + p.vy * dt
            p.a = math.max(0, p.life / 0.45)
        end
    end
end

function SpaceInvadersGame:updateScreenShake(dt)
    if self.shakeTime > 0 then
        self.shakeTime = math.max(0, self.shakeTime - dt)
        local strength = self.shakeMagnitude * (self.shakeTime / 0.2)
        self.shakeX = love.math.random(-100, 100) * 0.01 * strength
        self.shakeY = love.math.random(-100, 100) * 0.01 * strength
        if self.shakeTime == 0 then
            self.shakeMagnitude = 0
            self.shakeX = 0
            self.shakeY = 0
        end
    end
end

function SpaceInvadersGame:spawnUfo()
    local movingRight = love.math.random() < 0.5
    local w = 64
    local y = 56
    self.ufo = {
        x = movingRight and -w or (self.baseWidth + w),
        y = y,
        w = w,
        h = 24,
        vx = movingRight and (130 + self.level * 8) or (-130 - self.level * 8),
        points = ({ 50, 100, 150, 200 })[love.math.random(1, 4)],
    }
    self:playSfx("ufoSpawn", 0.03)
end

function SpaceInvadersGame:updateUfo(dt)
    if not self.ufo then
        self.ufoSpawnTimer = self.ufoSpawnTimer - dt
        if self.ufoSpawnTimer <= 0 then
            self:spawnUfo()
        end
        return
    end

    self.ufo.x = self.ufo.x + self.ufo.vx * dt
    if self.ufo.vx > 0 and self.ufo.x > self.baseWidth + self.ufo.w + 8 then
        self.ufo = nil
        self.ufoSpawnTimer = love.math.random(12, 18)
    elseif self.ufo.vx < 0 and self.ufo.x + self.ufo.w < -8 then
        self.ufo = nil
        self.ufoSpawnTimer = love.math.random(12, 18)
    end
end

function SpaceInvadersGame:updateScale()
    local w, h = love.graphics.getDimensions()
    self.scale = math.min(w / self.baseWidth, h / self.baseHeight)
    self.offsetX = (w - self.baseWidth * self.scale) * 0.5
    self.offsetY = (h - self.baseHeight * self.scale) * 0.5
end

function SpaceInvadersGame:keypressed(key)
    if key == "escape" then
        love.event.quit()
    elseif key == "return" and self.state == "title" then
        self.score = 0
        self.lives = 3
        self.level = 1
        self.state = "playing"
        self:resetRound()
    elseif key == "r" and (self.state == "gameover" or self.state == "title") then
        self.score = 0
        self.lives = 3
        self.level = 1
        self.state = "playing"
        self:resetRound()
    elseif key == "space" and self.state == "playing" then
        self:shootPlayerBullet()
    end
end

function SpaceInvadersGame:shootPlayerBullet()
    if self.player.shootCooldown > 0 then
        return
    end

    table.insert(self.playerBullets, {
        x = self.player.x + self.player.w * 0.5 - 3,
        y = self.player.y - 12,
        w = 6,
        h = 12,
    })
    self.player.shootCooldown = self.player.shootDelay
    self:playSfx("shoot", 0.05)
end

function SpaceInvadersGame:shootEnemyBullet()
    local lowestByColumn = {}
    for _, invader in ipairs(self.invaders) do
        local col = math.floor((invader.x + self.invaderW * 0.5) / (self.invaderW + self.invaderGapX))
        local current = lowestByColumn[col]
        if not current or invader.y > current.y then
            lowestByColumn[col] = invader
        end
    end

    local candidates = {}
    for _, invader in pairs(lowestByColumn) do
        table.insert(candidates, invader)
    end
    if #candidates == 0 then
        return
    end

    local shooter = candidates[love.math.random(1, #candidates)]
    table.insert(self.enemyBullets, {
        x = shooter.x + shooter.w * 0.5 - 3,
        y = shooter.y + shooter.h + 2,
        w = 6,
        h = 12,
    })
    self:playSfx("enemyShoot", 0.08)
end

function SpaceInvadersGame:updateInvaders(dt)
    if #self.invaders == 0 then
        self.level = self.level + 1
        self:resetRound()
        return
    end

    local minX = math.huge
    local maxX = -math.huge

    for _, invader in ipairs(self.invaders) do
        invader.x = invader.x + self.invaderDirection * self.invaderSpeed * dt
        if invader.x < minX then
            minX = invader.x
        end
        if invader.x + invader.w > maxX then
            maxX = invader.x + invader.w
        end
    end

    local hitEdge = minX <= 24 or maxX >= self.baseWidth - 24
    if hitEdge then
        self.invaderDirection = -self.invaderDirection
        for _, invader in ipairs(self.invaders) do
            invader.y = invader.y + self.invaderDropDistance
            if invader.y + invader.h >= self.player.y then
                self.state = "gameover"
                self:playSfx("gameOver")
            end
        end
    end
end

function SpaceInvadersGame:updatePlayer(dt)
    local move = 0
    if love.keyboard.isDown("left") or love.keyboard.isDown("a") then
        move = move - 1
    end
    if love.keyboard.isDown("right") or love.keyboard.isDown("d") then
        move = move + 1
    end
    self.player.x = self.player.x + move * self.playerSpeed * dt
    self.player.x = math.max(20, math.min(self.baseWidth - self.player.w - 20, self.player.x))

    self.player.shootCooldown = math.max(0, self.player.shootCooldown - dt)
    if love.keyboard.isDown("space") then
        self:shootPlayerBullet()
    end
end

function SpaceInvadersGame:updateBullets(dt)
    for i = #self.playerBullets, 1, -1 do
        local bullet = self.playerBullets[i]
        bullet.y = bullet.y - self.playerBulletSpeed * dt
        if bullet.y + bullet.h < 0 then
            table.remove(self.playerBullets, i)
        end
    end

    for i = #self.enemyBullets, 1, -1 do
        local bullet = self.enemyBullets[i]
        bullet.y = bullet.y + self.enemyBulletSpeed * dt
        if bullet.y > self.baseHeight then
            table.remove(self.enemyBullets, i)
        end
    end
end

function SpaceInvadersGame:damageShield(shield, amount)
    shield.hp = math.max(0, shield.hp - amount)
end

function SpaceInvadersGame:updateCollisions()
    for bi = #self.playerBullets, 1, -1 do
        local bullet = self.playerBullets[bi]
        local hit = false

        for si = #self.shields, 1, -1 do
            local shield = self.shields[si]
            if shield.hp > 0 and aabbOverlap(bullet, shield) then
                self:damageShield(shield, 1)
                table.remove(self.playerBullets, bi)
                hit = true
                break
            end
        end
        if not hit and self.ufo and aabbOverlap(bullet, self.ufo) then
            self.score = self.score + self.ufo.points
            self.highScore = math.max(self.highScore, self.score)
            self:spawnExplosion(self.ufo.x + self.ufo.w * 0.5, self.ufo.y + self.ufo.h * 0.5, 22, { 1.0, 0.42, 0.38 })
            self:triggerShake(0.16, 8)
            self.ufo = nil
            self.ufoSpawnTimer = love.math.random(14, 22)
            table.remove(self.playerBullets, bi)
            self:playSfx("ufoHit", 0.04)
            hit = true
        end
        if not hit then
            for ii = #self.invaders, 1, -1 do
                local invader = self.invaders[ii]
                if aabbOverlap(bullet, invader) then
                    self.score = self.score + invader.points
                    self.highScore = math.max(self.highScore, self.score)
                    self:spawnExplosion(invader.x + invader.w * 0.5, invader.y + invader.h * 0.5, 14, { 0.98, 0.72, 0.34 })
                    table.remove(self.invaders, ii)
                    table.remove(self.playerBullets, bi)
                    self:triggerShake(0.08, 4)
                    self:playSfx("invaderHit", 0.12)
                    hit = true
                    break
                end
            end
        end
    end

    for bi = #self.enemyBullets, 1, -1 do
        local bullet = self.enemyBullets[bi]
        local removed = false

        for si = #self.shields, 1, -1 do
            local shield = self.shields[si]
            if shield.hp > 0 and aabbOverlap(bullet, shield) then
                self:damageShield(shield, 1)
                table.remove(self.enemyBullets, bi)
                removed = true
                break
            end
        end
        if not removed and aabbOverlap(bullet, self.player) then
            table.remove(self.enemyBullets, bi)
            self.lives = self.lives - 1
            self.flashTimer = 0.15
            self:spawnExplosion(self.player.x + self.player.w * 0.5, self.player.y + self.player.h * 0.5, 20, { 0.35, 0.85, 1.0 })
            self:triggerShake(0.22, 11)
            self:playSfx("playerHit", 0.03)
            if self.lives <= 0 then
                self.state = "gameover"
                self:playSfx("gameOver")
            else
                self.player.x = self.baseWidth * 0.5 - self.player.w * 0.5
            end
        end
    end
end

function SpaceInvadersGame:updateEnemyShooting(dt)
    self.enemyShootTimer = self.enemyShootTimer - dt
    if self.enemyShootTimer <= 0 then
        self:shootEnemyBullet()
        local levelFactor = math.min(0.55, (self.level - 1) * 0.03)
        self.enemyShootTimer = math.max(0.3, self.enemyShootInterval - levelFactor)
    end
end

function SpaceInvadersGame:update(dt)
    self.titlePulse = self.titlePulse + dt
    self:updateParticles(dt)
    self:updateScreenShake(dt)
    self:updateAudio()
    if self.state ~= "playing" then
        return
    end

    self.flashTimer = math.max(0, self.flashTimer - dt)
    self:updatePlayer(dt)
    self:updateInvaders(dt)
    self:updateEnemyShooting(dt)
    self:updateUfo(dt)
    self:updateBullets(dt)
    self:updateCollisions()
end

function SpaceInvadersGame:drawHUD()
    love.graphics.setColor(0.9, 0.95, 1.0)
    love.graphics.print(("SCORE: %06d"):format(self.score), 24, 16)
    love.graphics.print(("HI: %06d"):format(self.highScore), 360, 16)
    love.graphics.print(("LIVES: %d"):format(self.lives), 760, 16)
    love.graphics.print(("LEVEL: %d"):format(self.level), 24, 44)
    if self.ufo then
        love.graphics.setColor(0.95, 0.52, 0.48)
        love.graphics.print(("UFO: %d"):format(self.ufo.points), 760, 44)
    end
end

function SpaceInvadersGame:drawShields()
    for _, shield in ipairs(self.shields) do
        if shield.hp > 0 then
            local ratio = shield.hp / shield.maxHp
            love.graphics.setColor(0.2, 0.85 * ratio + 0.15, 0.4, 1)
            love.graphics.rectangle("fill", shield.x, shield.y, shield.w, shield.h, 5, 5)
            love.graphics.setColor(0.05, 0.15, 0.08)
            love.graphics.rectangle("line", shield.x, shield.y, shield.w, shield.h, 5, 5)
        end
    end
end

function SpaceInvadersGame:drawInvaders()
    for _, invader in ipairs(self.invaders) do
        local x = invader.x
        local y = invader.y
        local w = invader.w
        local h = invader.h

        if invader.kind == "ufo" then
            love.graphics.setColor(0.92, 0.26, 0.34)
            love.graphics.rectangle("fill", x + 2, y + h * 0.45, w - 4, h * 0.45, 4, 4)
            love.graphics.setColor(1.0, 0.60, 0.35)
            love.graphics.rectangle("fill", x + w * 0.24, y + 2, w * 0.52, h * 0.45, 4, 4)
            love.graphics.setColor(0.25, 0.06, 0.10)
            love.graphics.rectangle("line", x + 2, y + h * 0.45, w - 4, h * 0.45, 4, 4)
        elseif invader.kind == "squid" then
            love.graphics.setColor(0.70, 0.96, 0.48)
            love.graphics.rectangle("fill", x + w * 0.2, y + 2, w * 0.6, h * 0.55, 4, 4)
            love.graphics.rectangle("fill", x + 4, y + h * 0.45, w * 0.18, h * 0.45, 2, 2)
            love.graphics.rectangle("fill", x + w * 0.82 - 4, y + h * 0.45, w * 0.18, h * 0.45, 2, 2)
            love.graphics.setColor(0.10, 0.22, 0.08)
            love.graphics.rectangle("fill", x + w * 0.34, y + h * 0.24, 3, 3)
            love.graphics.rectangle("fill", x + w * 0.58, y + h * 0.24, 3, 3)
        else
            love.graphics.setColor(0.40, 0.82, 1.0)
            love.graphics.rectangle("fill", x + 4, y + 3, w - 8, h * 0.52, 4, 4)
            love.graphics.rectangle("fill", x + 1, y + h * 0.5, w - 2, h * 0.28, 3, 3)
            love.graphics.rectangle("fill", x + 6, y + h * 0.7, 6, h * 0.24, 2, 2)
            love.graphics.rectangle("fill", x + w - 12, y + h * 0.7, 6, h * 0.24, 2, 2)
            love.graphics.setColor(0.05, 0.18, 0.28)
            love.graphics.rectangle("fill", x + w * 0.3, y + h * 0.2, 3, 3)
            love.graphics.rectangle("fill", x + w * 0.62, y + h * 0.2, 3, 3)
        end
    end
end

function SpaceInvadersGame:drawUfo()
    if not self.ufo then
        return
    end
    love.graphics.setColor(0.96, 0.3, 0.3)
    love.graphics.rectangle("fill", self.ufo.x, self.ufo.y + 8, self.ufo.w, self.ufo.h - 8, 6, 6)
    love.graphics.setColor(0.99, 0.56, 0.44)
    love.graphics.rectangle("fill", self.ufo.x + 12, self.ufo.y, self.ufo.w - 24, 10, 6, 6)
    love.graphics.setColor(0.35, 0.08, 0.08)
    love.graphics.rectangle("line", self.ufo.x, self.ufo.y + 8, self.ufo.w, self.ufo.h - 8, 6, 6)
end

function SpaceInvadersGame:drawBullets()
    love.graphics.setColor(0.95, 0.95, 1.0)
    for _, bullet in ipairs(self.playerBullets) do
        love.graphics.rectangle("fill", bullet.x, bullet.y, bullet.w, bullet.h, 2, 2)
    end

    love.graphics.setColor(1.0, 0.42, 0.34)
    for _, bullet in ipairs(self.enemyBullets) do
        love.graphics.rectangle("fill", bullet.x, bullet.y, bullet.w, bullet.h, 2, 2)
    end
end

function SpaceInvadersGame:drawPlayer()
    if self.flashTimer > 0 and math.floor(self.flashTimer * 60) % 2 == 0 then
        return
    end
    love.graphics.setColor(0.22, 0.8, 1.0)
    love.graphics.rectangle("fill", self.player.x, self.player.y, self.player.w, self.player.h, 4, 4)
    love.graphics.setColor(0.10, 0.25, 0.4)
    love.graphics.rectangle("fill", self.player.x + self.player.w * 0.35, self.player.y - 10, self.player.w * 0.3, 10, 2, 2)
end

function SpaceInvadersGame:drawParticles()
    for _, p in ipairs(self.particles) do
        love.graphics.setColor(p.r, p.g, p.b, p.a)
        love.graphics.rectangle("fill", p.x, p.y, p.size, p.size)
    end
end

function SpaceInvadersGame:drawOverlay()
    if self.state == "title" then
        local pulse = 0.5 + 0.5 * math.sin(self.titlePulse * 3.2)
        love.graphics.setColor(0.08, 0.10, 0.2, 0.92)
        love.graphics.rectangle("fill", 120, 120, self.baseWidth - 240, self.baseHeight - 240, 12, 12)
        love.graphics.setColor(0.2, 0.35, 0.7, 0.85)
        love.graphics.rectangle("line", 120, 120, self.baseWidth - 240, self.baseHeight - 240, 12, 12)
        love.graphics.setColor(0.95, 0.98, 1.0)
        love.graphics.printf("SPACE INVADERS", 0, self.baseHeight * 0.28, self.baseWidth, "center")
        love.graphics.setColor(0.8, 0.88, 0.96)
        love.graphics.printf("Arrow Keys / A,D to move\nSpace to shoot\nShoot all invaders before they reach you.", 0, self.baseHeight * 0.40, self.baseWidth, "center")
        love.graphics.setColor(0.95, 0.98, 1.0, 0.45 + pulse * 0.55)
        love.graphics.printf("PRESS ENTER TO START", 0, self.baseHeight * 0.57, self.baseWidth, "center")
    elseif self.state == "gameover" then
        love.graphics.setColor(0.96, 0.34, 0.30)
        love.graphics.printf("GAME OVER", 0, self.baseHeight * 0.42, self.baseWidth, "center")
        love.graphics.setColor(0.9, 0.92, 1.0)
        love.graphics.printf("Press R to restart", 0, self.baseHeight * 0.48, self.baseWidth, "center")
    end
end

function SpaceInvadersGame:draw()
    love.graphics.clear(0.03, 0.04, 0.08)

    love.graphics.push()
    love.graphics.translate(self.offsetX, self.offsetY)
    love.graphics.scale(self.scale, self.scale)
    love.graphics.translate(self.shakeX, self.shakeY)

    love.graphics.setColor(0.05, 0.07, 0.12)
    love.graphics.rectangle("fill", 0, 0, self.baseWidth, self.baseHeight)

    for i = 1, 80 do
        local x = (i * 97) % self.baseWidth
        local y = (i * 211) % self.baseHeight
        love.graphics.setColor(0.8, 0.9, 1.0, 0.16)
        love.graphics.points(x, y)
    end

    self:drawHUD()
    self:drawShields()
    self:drawInvaders()
    self:drawUfo()
    self:drawBullets()
    self:drawPlayer()
    self:drawParticles()
    self:drawOverlay()

    love.graphics.pop()
end

return SpaceInvadersGame
