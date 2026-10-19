-- 截图专用入口：加载 main 后，预热完成时打开财富榜页面并保持，供 -screenshot 抓取。
require "main"

local Preloader = require("ResourcePreloader")
local Page = require("LeaderboardUI")
local Deployment = require("DeploymentUI")

local baseStart = Start
local frames_ = 0
local opened_ = false

---@param eventType string
---@param eventData UpdateEventData
function ShotUpdate(eventType, eventData)
    frames_ = frames_ + 1
    if frames_ % 60 == 0 then
        print("[SHOT-DRIVER] frame=" .. frames_ .. " ready=" .. tostring(Preloader.IsReady()))
    end
    if opened_ or frames_ < 30 then return end
    if not Preloader.IsReady() then return end
    opened_ = true
    Deployment.Hide()
    Page.Show()
    print("[SHOT-DRIVER] 已打开财富榜页面")
end

function Start()
    baseStart()
    SubscribeToEvent("Update", "ShotUpdate")
    print("[SHOT-DRIVER] 入口已接管")
end
