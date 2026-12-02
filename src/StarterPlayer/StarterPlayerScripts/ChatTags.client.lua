--[[
	ChatTags  (LocalScript)
	Location: StarterPlayer/StarterPlayerScripts/ChatTags

	Prefixes chat messages with [VIP] (VIP game pass) and the sender's
	leaderboard title. Reads Player attributes set by PlayerService /
	MonetizationService: "IsVIP" (boolean) and "Title" (string).

	Requires TextChatService (default in new experiences). Legacy chat is not supported.
	Title tiers are colour-coded, VIP is gold, haloed players get the 😇 prefix.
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
		-- Tier colour by title keyword (cheap, no lookup table needed on the client).
		local color = "#B0C4FF"
		if title:find("Final Boss") or title:find("Literally Him") then
			color = "#FF4FA0"
		elseif title:find("Gigachad") or title:find("Sigma") then
			color = "#FFC83C"
		elseif title:find("Rizzler") or title:find("Mogger") then
			color = "#78DCFF"
		end
		prefix ..= ("<font color='%s'>[%s]</font> "):format(color, title)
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
