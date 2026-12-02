--[[
	Main  (Script)
	Location: ServerScriptService/MoggingServer/Main

	Boot sequence for the Mogging Simulator server. The ONLY Script in the
	project; everything else is a ModuleScript so load order is explicit.

	Order matters:
	  1. Remotes.Init          -> creates ReplicatedStorage/Remotes/* before any client asks
	  2. Services that LISTEN to DataService.ProfileLoaded connect their handlers
	  3. DataService.Init LAST -> starts loading players; listeners are already attached
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Modules = ReplicatedStorage:WaitForChild("Modules")
local Remotes = require(Modules.Remotes)

local DataService = require(script.Parent.DataService)
local MonetizationService = require(script.Parent.MonetizationService)
local StationService = require(script.Parent.StationService)
local LeaderboardService = require(script.Parent.LeaderboardService)
local NPCReactionService = require(script.Parent.NPCReactionService)
local PlayerService = require(script.Parent.PlayerService)
local LightingSetup = require(script.Parent.LightingSetup)

print("[MoggingServer] booting…")

Remotes.Init()
LightingSetup.Apply()
MonetizationService.Init()
StationService.Init()
LeaderboardService.Init()
NPCReactionService.Init()
PlayerService.Init()
DataService.Init()

print("[MoggingServer] all systems mogging ✅")
