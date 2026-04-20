local SpaceInvadersGame = require("src.space_invaders_game")

local game = nil

function love.load()
    love.graphics.setDefaultFilter("nearest", "nearest")
    love.math.setRandomSeed(os.time())
    game = SpaceInvadersGame.new()
end

function love.update(dt)
    game:update(dt)
end

function love.draw()
    game:draw()
end

function love.keypressed(key)
    game:keypressed(key)
end

function love.resize()
    if game then
        game:updateScale()
    end
end
