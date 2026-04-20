function love.conf(t)
    t.identity = "space_invaders_clone"
    t.version = "11.4"
    t.console = false

    t.window.title = "Space Invaders Clone"
    t.window.width = 960
    t.window.height = 720
    t.window.resizable = true
    t.window.vsync = 1
    t.window.msaa = 0

    t.modules.physics = false
    t.modules.video = false
end
