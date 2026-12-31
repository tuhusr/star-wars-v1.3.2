--!strict
-- Star Wars' own menu, opened with F1: Darth Vader and the Millennium Falcon, without our F12 mod menu.
-- Needs VISE's scripts/lib/ui_kit*.luau. Talks to battle_vader.luau and falcon.luau by the same events the mod menu uses.
local UI = require("ui_kit")
local page: any
page = UI.page({
    title = "Star Wars",
    tabs = {
        { name = "Darth Vader", rows = {
            UI.toggle("Play as Darth Vader", false, function(on: boolean)
                vise.events.emit("vader:switch", { on = on })
            end, { id = "vader", desc = "Become Darth Vader, or yourself again. On foot, not in a mission." }),
        } },
        { name = "Millennium Falcon", rows = {
            UI.toggle("Millennium Falcon", false, function(on: boolean)
                vise.events.emit("falcon:switch", { on = on })
            end, { id = "falcon", desc = "Puts the Falcon in front of you. It takes 35 m of open ground. Land before turning it off." }),
            UI.action("Call the Falcon", function()
                page:close()
                vise.events.emit("falcon:call", {})
            end, { desc = "It flies in, lands, lets its ramp down and takes you up. Stand on open, flat ground." }),
        } },
    },
    on_open = function()
        vise.events.emit("vader:ask")
        vise.events.emit("falcon:ask")
    end,
})
UI.open_with(page, { key = "F1" })

-- what is on now, so the switches show it
for index, id in { "vader", "falcon" } do
    vise.events.on(id .. ":there", function(there: any)
        if type(there) == "table" then page.tabs[index].list:set_value(id, there.on == true) end
    end)
end
vise.log("sw_switch: ready (F1)")
