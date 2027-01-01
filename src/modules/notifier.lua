--[[
    Blox Fruits Notifier Module (v2.6.4 Optimized)
    - Validates trimmed Discord Webhook URL (hostname + /api/webhooks/<id>/<token>)
    - Checks HTTP response.StatusCode (200..299) & response.Success (detects 400/404/429)
    - Uses Utils.FormatNumber for Beli/HP & live Utils.GetMaxPlayers()
    - Anti-spam cooldown per JobId::TargetKey
]]

local Players = game:GetService("Players")

local Notifier = {}

local sentCache = {}

local function trimStr(val, Utils)
    if Utils and Utils.Trim then
        return Utils.Trim(val)
    end
    return tostring(val or ""):gsub("^%s+", ""):gsub("%s+$", "")
end

local function fmtNum(val, Utils)
    if Utils and Utils.FormatNumber then
        return Utils.FormatNumber(val)
    end
    return tostring(val or 0)
end

local function maxPlayers(Utils)
    if Utils and Utils.GetMaxPlayers then
        return Utils.GetMaxPlayers()
    end
    return 12
end

function Notifier.IsValidWebhookURL(webhookUrl, Utils)
    local url = trimStr(webhookUrl, Utils)
    if url == "" then return false, url end
    local lower = url:lower()
    local host = lower:match("^https://([^/%?]+)")
    if not host then return false, url end
    local validHost = (host == "discord.com"
        or host == "discordapp.com"
        or host == "canary.discord.com"
        or host == "ptb.discord.com"
        or host == "canary.discordapp.com"
        or host == "ptb.discordapp.com")
    if not validHost then return false, url end
    if not lower:match("^https://[^/]+/api/webhooks/%d+/[^/%s]+") then
        return false, url
    end
    return true, url
end

local function canNotify(key, cooldownSeconds)
    local now = os.time()
    local cd = tonumber(cooldownSeconds) or 120
    local cacheKey = tostring(game.JobId) .. "::" .. tostring(key)
    local last = sentCache[cacheKey]
    if last and (now - last) < cd then
        return false
    end
    sentCache[cacheKey] = now
    return true
end

function Notifier.ResetCooldowns()
    table.clear(sentCache)
end

local function sendWebhook(webhookUrl, payload, Utils)
    local valid, url = Notifier.IsValidWebhookURL(webhookUrl, Utils)
    if not valid then
        return false, "Invalid or empty Discord Webhook URL"
    end

    local body = Utils.JsonEncode(payload)
    local response, err = Utils.HttpRequest({
        Url = url,
        Method = "POST",
        Headers = { ["Content-Type"] = "application/json" },
        Body = body,
    })

    if not response then
        warn("[Notifier] Failed to send webhook: " .. tostring(err))
        return false, err
    end

    local status = tonumber(response.StatusCode)
    if (response.Success == false) or (status and (status < 200 or status >= 300)) then
        local msg = (status == 429) and "Rate limited (HTTP 429)" or ("HTTP " .. tostring(status or "Error"))
        warn("[Notifier] Discord rejected webhook: " .. msg)
        return false, msg
    end

    return true
end

function Notifier.TestWebhook(webhookUrl, Utils)
    local payload = {
        username = "Delta Blox Fruits Finder",
        embeds = {
            {
                title = "✅ Webhook Connection Test Successful!",
                description = "Delta is connected to your Discord server and ready for alerts.",
                color = 0x2ECC71,
                fields = {
                    { name = "🎮 Place ID", value = string.format("`%s`", tostring(game.PlaceId)), inline = true },
                    { name = "🆔 Server Job ID", value = string.format("`%s`", tostring(game.JobId)), inline = true },
                },
                footer = { text = "Delta Blox Fruits Finder • v2.6.4" },
                timestamp = os.date("!%Y-%m-%dT%H:%M:%SZ"),
            }
        }
    }
    return sendWebhook(webhookUrl, payload, Utils)
end

function Notifier.NotifyFruit(fruit, Config, Constants, Utils)
    if not canNotify("fruit::" .. tostring(fruit.BaseName or fruit.Name), Config.AlertCooldownSeconds) then
        return false
    end

    local placeId = game.PlaceId
    local seaName = Constants.SeaNames[placeId] or ("Sea " .. tostring(Utils.GetCurrentSea()))
    local joinScript = Utils.GetJoinScript(placeId, game.JobId)
    local playerCount = #Players:GetPlayers()
    local cap = maxPlayers(Utils)
    local color = Constants.RarityColors[fruit.Rarity] or 0xE67E22

    if Config.NotifyInGame then
        Utils.Notify("🍎 Spawned Fruit: " .. fruit.Name, "Rarity: " .. fruit.RarityName .. " | " .. tostring(fruit.Distance or 0) .. "m", 7)
    end
    if Config.SoundAlert then
        Utils.PlayAlertSound()
    end

    local okUrl = Notifier.IsValidWebhookURL(Config.WebhookURL, Utils)
    if Config.WebhookEnabled and okUrl then
        local payload = {
            username = "Delta Fruit Finder",
            content = "@everyone 🚨 **A fruit matching your filter spawned!**",
            embeds = {
                {
                    title = string.format("🍇 Fruit: %s", fruit.Name),
                    description = string.format("**Rarity:** `%s` (Tier %d/5)\n**Price:** $%s Beli\n**Distance:** %d m",
                        fruit.RarityName, fruit.Rarity, fmtNum(fruit.Price, Utils), fruit.Distance or 0),
                    color = color,
                    fields = {
                        { name = "🌊 Sea", value = seaName, inline = true },
                        { name = "👥 Players", value = string.format("%d / %d", playerCount, cap), inline = true },
                        { name = "🆔 Server JobId", value = string.format("```%s```", tostring(game.JobId)), inline = false },
                        { name = "⚡ Direct Join Code:", value = string.format("```lua\n%s\n```", joinScript), inline = false },
                    },
                    footer = { text = "Delta Blox Fruits Finder • v2.6.4" },
                    timestamp = os.date("!%Y-%m-%dT%H:%M:%SZ"),
                }
            }
        }
        task.spawn(function() sendWebhook(Config.WebhookURL, payload, Utils) end)
    end
    return true
end

function Notifier.NotifyBoss(boss, Config, Constants, Utils)
    if not canNotify("boss::" .. tostring(boss.Name), Config.AlertCooldownSeconds) then
        return false
    end

    local placeId = game.PlaceId
    local seaName = Constants.SeaNames[placeId] or ("Sea " .. tostring(Utils.GetCurrentSea()))
    local joinScript = Utils.GetJoinScript(placeId, game.JobId)
    local playerCount = #Players:GetPlayers()
    local cap = maxPlayers(Utils)
    local color = (boss.Type == "Elite") and Constants.SpecialColors.Elite or Constants.SpecialColors.Boss

    if Config.NotifyInGame then
        Utils.Notify("👑 Boss: " .. boss.Name, "Type: " .. boss.Type .. " | HP: " .. tostring(boss.HealthPercent) .. "%", 6)
    end
    if Config.SoundAlert then
        Utils.PlayAlertSound()
    end

    local okUrl = Notifier.IsValidWebhookURL(Config.WebhookURL, Utils)
    if Config.WebhookEnabled and okUrl then
        local payload = {
            username = "Delta Boss Finder",
            content = "⚔️ **An active boss has been detected!**",
            embeds = {
                {
                    title = string.format("👑 Boss: %s", boss.Name),
                    description = string.format("**Type:** `%s`\n**Health:** %s / %s (%d%%)\n**Distance:** %d m",
                        boss.Type, fmtNum(boss.Health, Utils), fmtNum(boss.MaxHealth, Utils), boss.HealthPercent, boss.Distance or 0),
                    color = color,
                    fields = {
                        { name = "🌊 Sea", value = seaName, inline = true },
                        { name = "👥 Players", value = string.format("%d / %d", playerCount, cap), inline = true },
                        { name = "🆔 Server JobId", value = string.format("```%s```", tostring(game.JobId)), inline = false },
                        { name = "⚡ Direct Join Code:", value = string.format("```lua\n%s\n```", joinScript), inline = false },
                    },
                    footer = { text = "Delta Blox Fruits Finder • v2.6.4" },
                    timestamp = os.date("!%Y-%m-%dT%H:%M:%SZ"),
                }
            }
        }
        task.spawn(function() sendWebhook(Config.WebhookURL, payload, Utils) end)
    end
    return true
end

function Notifier.NotifyMirage(mirageData, Config, Constants, Utils)
    local eventName = (mirageData and mirageData.Name) or "Mirage Island"
    if not canNotify("event::" .. eventName, Config.AlertCooldownSeconds) then
        return false
    end

    local placeId = game.PlaceId
    local seaName = Constants.SeaNames[placeId] or "Sea 3"
    local joinScript = Utils.GetJoinScript(placeId, game.JobId)
    local color = (mirageData and mirageData.Type == "Kitsune")
        and Constants.SpecialColors.Kitsune
        or Constants.SpecialColors.Mirage
    local distText = (mirageData and mirageData.Distance and mirageData.Distance > 0)
        and (" (" .. tostring(mirageData.Distance) .. "m)") or ""

    if Config.NotifyInGame then
        Utils.Notify("🏝️ " .. eventName .. "!", eventName .. " detected" .. distText .. "!", 10)
    end
    if Config.SoundAlert then Utils.PlayAlertSound() end

    local okUrl = Notifier.IsValidWebhookURL(Config.WebhookURL, Utils)
    if Config.WebhookEnabled and okUrl then
        local payload = {
            username = "Delta Event Finder",
            content = "@everyone 🏝️ **Rare Event: " .. eventName .. " appeared!**",
            embeds = {
                {
                    title = "🏝️ " .. eventName .. " is active!",
                    description = "Event island detected on the current server map." .. distText,
                    color = color,
                    fields = {
                        { name = "🌊 Sea", value = seaName, inline = true },
                        { name = "🆔 Job ID", value = string.format("```%s```", tostring(game.JobId)), inline = false },
                        { name = "⚡ Direct Join Code:", value = string.format("```lua\n%s\n```", joinScript), inline = false },
                    },
                    footer = { text = "Delta Blox Fruits Finder • v2.6.4" },
                    timestamp = os.date("!%Y-%m-%dT%H:%M:%SZ"),
                }
            }
        }
        task.spawn(function() sendWebhook(Config.WebhookURL, payload, Utils) end)
    end
    return true
end

function Notifier.NotifyFullMoon(moonData, Config, Constants, Utils)
    if not canNotify("event::FullMoon", Config.AlertCooldownSeconds) then
        return false
    end

    local placeId = game.PlaceId
    local seaName = Constants.SeaNames[placeId] or "Blox Fruits"
    local joinScript = Utils.GetJoinScript(placeId, game.JobId)
    local desc = (moonData and moonData.Description) or "Full Moon Active"

    if Config.NotifyInGame then
        Utils.Notify("🌕 Full Moon!", desc, 10)
    end
    if Config.SoundAlert then Utils.PlayAlertSound() end

    local okUrl = Notifier.IsValidWebhookURL(Config.WebhookURL, Utils)
    if Config.WebhookEnabled and okUrl then
        local payload = {
            username = "Delta Event Finder",
            content = "🌕 **" .. desc .. " in this server!**",
            embeds = {
                {
                    title = "🌕 " .. desc,
                    description = "Ready for Race V4 trials and Mirage resonance!",
                    color = Constants.SpecialColors.FullMoon,
                    fields = {
                        { name = "🌊 Sea", value = seaName, inline = true },
                        { name = "🆔 Job ID", value = string.format("```%s```", tostring(game.JobId)), inline = false },
                        { name = "⚡ Direct Join Code:", value = string.format("```lua\n%s\n```", joinScript), inline = false },
                    },
                    footer = { text = "Delta Blox Fruits Finder • v2.6.4" },
                    timestamp = os.date("!%Y-%m-%dT%H:%M:%SZ"),
                }
            }
        }
        task.spawn(function() sendWebhook(Config.WebhookURL, payload, Utils) end)
    end
    return true
end

function Notifier.NotifySwordDealer(dealerData, Config, Constants, Utils)
    if not canNotify("event::SwordDealer", Config.AlertCooldownSeconds) then
        return false
    end

    local placeId = game.PlaceId
    local joinScript = Utils.GetJoinScript(placeId, game.JobId)
    local distText = (dealerData and dealerData.Distance and dealerData.Distance > 0)
        and (" (" .. tostring(dealerData.Distance) .. "m)") or ""

    if Config.NotifyInGame then
        Utils.Notify("⚔️ Legendary Sword Dealer!", "Available in Sea 2 (Saishi / Oroshi / Shizu)" .. distText, 8)
    end
    if Config.SoundAlert then Utils.PlayAlertSound() end

    local okUrl = Notifier.IsValidWebhookURL(Config.WebhookURL, Utils)
    if Config.WebhookEnabled and okUrl then
        local payload = {
            username = "Delta Event Finder",
            content = "⚔️ **Legendary Sword Dealer is in this server (Sea 2)!**",
            embeds = {
                {
                    title = "⚔️ Legendary Sword Dealer detected",
                    description = "Sells one of the legendary swords: **Saishi, Oroshi, or Shizu** (2,000,000 Beli)." .. distText,
                    color = Constants.SpecialColors.SwordDealer,
                    fields = {
                        { name = "🆔 Job ID", value = string.format("```%s```", tostring(game.JobId)), inline = false },
                        { name = "⚡ Direct Join Code:", value = string.format("```lua\n%s\n```", joinScript), inline = false },
                    },
                    footer = { text = "Delta Blox Fruits Finder • v2.6.4" },
                    timestamp = os.date("!%Y-%m-%dT%H:%M:%SZ"),
                }
            }
        }
        task.spawn(function() sendWebhook(Config.WebhookURL, payload, Utils) end)
    end
    return true
end

return Notifier
