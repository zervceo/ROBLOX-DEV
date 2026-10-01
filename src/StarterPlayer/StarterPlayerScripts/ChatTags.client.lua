--[[
	ChatTags  (LocalScript)
	Location: StarterPlayer/StarterPlayerScripts/ChatTags

	Prefixes chat messages with [VIP] (VIP game pass) and the sender's
	leaderboard title. Reads Player attributes set by PlayerService /
	MonetizationService: "IsVIP" (boolean) and "Title" (string).

	Requires TextChatService (default in new experiences). Legacy chat is not supported.
	VISUAL POLISH TODO: rich-text colors per title tier, VIP gold, halo emoji for HasHalo.
]]

local Players = game:GetService("Players")
local TextChatService = game:GetService("TextChatService")

TextChatService.OnIncomingMessage = function(message)
	local source = message.TextSource
	if not source then
		return nil
	end
	local sender = Players:GetPlayerByUserId(source.UserId)
	if not sender then
		return nil
	end

	local prefix = ""
	if sender:GetAttribute("IsVIP") then
		prefix ..= "<font color='#FFD700'>[VIP]</font> "
	end
	local title = sender:GetAttribute("Title")
	if title and title ~= "" then
		prefix ..= ("<font color='#B0C4FF'>[%s]</font> "):format(title)
	end
	if sender:GetAttribute("HasHalo") then
		prefix ..= "😇 "
	end

	if prefix == "" then
		return nil
	end
	local props = Instance.new("TextChatMessageProperties")
	props.PrefixText = prefix .. message.PrefixText
	return props
end
