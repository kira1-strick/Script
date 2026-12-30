--[[
    Blox Fruits Notifier Module
    Sends rich Discord Webhook embeds and in-game alerts for fruits, bosses, and events.
]]

local Players = game:GetService("Players")

local Notifier = {}

-- Send Webhook Payload via Utils.HttpRequest
local function sendWebhook(webhookUrl, payload, Utils)
    if not webhookUrl or webhookUrl == "" or not webhookUrl:find("discord") then
        return false, "Invalid or empty Discord Webhook URL"
    end

    local body = Utils.JsonEncode(payload)
    local response, err = Utils.HttpRequest({
        Url = webhookUrl,
        Method = "POST",
        Headers = {
            ["Content-Type"] = "application/json",
        },
        Body = body,
    })

    if not response then
        warn("[Notifier] Failed to send webhook: " .. tostring(err))
        return false, err
    end

    return true
end

-- Test Webhook function
function Notifier.TestWebhook(webhookUrl, Utils)
    local payload = {
        username = "Delta Blox Fruits Finder",
        avatar_url = "https://raw.githubusercontent.com/slam27893-del/Script/main/assets/icon.png",
        embeds = {
            {
                title = "✅ Webhook Connection Test Successful!",
                description = "Delta has been successfully connected to your Discord server.\nYou are now ready to receive fruit, boss, and Mirage alerts!",
                color = 0x2ECC71, -- Emerald Green
                fields = {
                    {
                        name = "🎮 Current Location",
                        value = string.format("Place ID: `%s`", tostring(game.PlaceId)),
                        inline = true,
                    },
                    {
                        name = "🆔 Server Job ID",
                        value = string.format("`%s`", tostring(game.JobId)),
                        inline = true,
                    },
                },
                footer = {
                    text = "Delta Blox Fruits Finder • Active & Connected",
                },
                timestamp = os.date("!%Y-%m-%dT%H:%M:%SZ"),
            }
        }
    }

    return sendWebhook(webhookUrl, payload, Utils)
end

-- Notify Spawned Fruit
function Notifier.NotifyFruit(fruit, Config, Constants, Utils)
    local placeId = game.PlaceId
    local seaName = Constants.SeaNames[placeId] or ("Sea " .. tostring(Utils.GetCurrentSea()))
    local joinScript = Utils.GetJoinScript(placeId, game.JobId)
    local playerCount = #Players:GetPlayers()
    local color = Constants.RarityColors[fruit.Rarity] or 0xE67E22

    -- 1. In-game notifications
    if Config.NotifyInGame then
        Utils.Notify("🍎 Spawned Fruit: " .. fruit.Name, "Rarity: " .. fruit.RarityName .. " (" .. fruit.English .. ")", 7)
    end
    if Config.SoundAlert then
        Utils.PlayAlertSound()
    end

    -- 2. Discord Webhook notification
    if Config.WebhookEnabled and Config.WebhookURL and Config.WebhookURL ~= "" then
        local payload = {
            username = "Delta Fruit Finder",
            content = "@everyone 🚨 **A rare fruit has been found in this server!**",
            embeds = {
                {
                    title = string.format("🍇 Fruit: %s (%s)", fruit.Name, fruit.English),
                    description = string.format("**Rarity:** `%s` (Level %d/5)\n**Price:** $%s Beli\n**Current Distance:** %d m",
                        fruit.RarityName, fruit.Rarity, tostring(fruit.Price), fruit.Distance or 0),
                    color = color,
                    fields = {
                        {
                            name = "🌊 Sea",
                            value = seaName,
                            inline = true,
                        },
                        {
                            name = "👥 Players in Server",
                            value = string.format("%d / 12", playerCount),
                            inline = true,
                        },
                        {
                            name = "🆔 Server JobId",
                            value = string.format("```%s```", tostring(game.JobId)),
                            inline = false,
                        },
                        {
                            name = "⚡ Direct Join Code (copy and run it on your main account):",
                            value = string.format("```lua\n%s\n```", joinScript),
                            inline = false,
                        },
                    },
                    footer = {
                        text = "Delta Blox Fruits Finder • Redz Style",
                    },
                    timestamp = os.date("!%Y-%m-%dT%H:%M:%SZ"),
                }
            }
        }

        task.spawn(function()
            sendWebhook(Config.WebhookURL, payload, Utils)
        end)
    end
end

-- Notify Boss Found
function Notifier.NotifyBoss(boss, Config, Constants, Utils)
    local placeId = game.PlaceId
    local seaName = Constants.SeaNames[placeId] or ("Sea " .. tostring(Utils.GetCurrentSea()))
    local joinScript = Utils.GetJoinScript(placeId, game.JobId)
    local playerCount = #Players:GetPlayers()
    local color = (boss.Type == "Elite") and Constants.SpecialColors.Elite or Constants.SpecialColors.Boss

    -- In-game notification
    if Config.NotifyInGame then
        Utils.Notify("👑 Boss Detected: " .. boss.Name, "Type: " .. boss.Type .. " | Health: " .. tostring(boss.HealthPercent) .. "%", 6)
    end
    if Config.SoundAlert then
        Utils.PlayAlertSound()
    end

    -- Discord Webhook notification
    if Config.WebhookEnabled and Config.WebhookURL and Config.WebhookURL ~= "" then
        local payload = {
            username = "Delta Boss Finder",
            content = "⚔️ **An active boss has been detected in this server!**",
            embeds = {
                {
                    title = string.format("👑 Boss: %s (%s)", boss.Name, boss.English or boss.Name),
                    description = string.format("**Type:** `%s`\n**Health:** %d / %d (%d%%)\n**Distance:** %d m",
                        boss.Type, boss.Health, boss.MaxHealth, boss.HealthPercent, boss.Distance or 0),
                    color = color,
                    fields = {
                        {
                            name = "🌊 Sea",
                            value = seaName,
                            inline = true,
                        },
                        {
                            name = "👥 Players in Server",
                            value = string.format("%d / 12", playerCount),
                            inline = true,
                        },
                        {
                            name = "🆔 Server JobId",
                            value = string.format("```%s```", tostring(game.JobId)),
                            inline = false,
                        },
                        {
                            name = "⚡ Main Account Join Code:",
                            value = string.format("```lua\n%s\n```", joinScript),
                            inline = false,
                        },
                    },
                    footer = {
                        text = "Delta Blox Fruits Finder • Boss Tracker",
                    },
                    timestamp = os.date("!%Y-%m-%dT%H:%M:%SZ"),
                }
            }
        }

        task.spawn(function()
            sendWebhook(Config.WebhookURL, payload, Utils)
        end)
    end
end

-- Notify Mirage Island
function Notifier.NotifyMirage(mirageData, Config, Constants, Utils)
    local placeId = game.PlaceId
    local seaName = Constants.SeaNames[placeId] or "Sea 3"
    local joinScript = Utils.GetJoinScript(placeId, game.JobId)

    if Config.NotifyInGame then
        Utils.Notify("🏝️ Mirage Island!", "Mirage Island has been found in the current server!", 10)
    end
    if Config.SoundAlert then
        Utils.PlayAlertSound()
    end

    if Config.WebhookEnabled and Config.WebhookURL and Config.WebhookURL ~= "" then
        local payload = {
            username = "Delta Event Finder",
            content = "@everyone 🏝️ **Rare Event: Mirage Island has appeared!**",
            embeds = {
                {
                    title = "🏝️ Mirage Island is now active!",
                    description = "The island is currently on the map. Get ready to activate Race V4 or obtain the Gears!",
                    color = Constants.SpecialColors.Mirage,
                    fields = {
                        {
                            name = "🌊 Sea",
                            value = seaName,
                            inline = true,
                        },
                        {
                            name = "🆔 Job ID",
                            value = string.format("```%s```", tostring(game.JobId)),
                            inline = false,
                        },
                        {
                            name = "⚡ Main Account Join Code:",
                            value = string.format("```lua\n%s\n```", joinScript),
                            inline = false,
                        },
                    },
                    footer = {
                        text = "Delta Blox Fruits Finder • Mirage Detector",
                    },
                    timestamp = os.date("!%Y-%m-%dT%H:%M:%SZ"),
                }
            }
        }

        task.spawn(function()
            sendWebhook(Config.WebhookURL, payload, Utils)
        end)
    end
end

-- Notify Full Moon
function Notifier.NotifyFullMoon(moonData, Config, Constants, Utils)
    local placeId = game.PlaceId
    local seaName = Constants.SeaNames[placeId] or "Blox Fruits"
    local joinScript = Utils.GetJoinScript(placeId, game.JobId)

    if Config.NotifyInGame then
        Utils.Notify("🌕 Full Moon!", "The moon is at 100% in the current server!", 10)
    end
    if Config.SoundAlert then
        Utils.PlayAlertSound()
    end

    if Config.WebhookEnabled and Config.WebhookURL and Config.WebhookURL ~= "" then
        local payload = {
            username = "Delta Event Finder",
            content = "🌕 **Full Moon (100%) in this server!**",
            embeds = {
                {
                    title = "🌕 Full Moon (Active)",
                    description = "This server is at peak Full Moon (ready for Race V4 trials and the lever)!",
                    color = Constants.SpecialColors.FullMoon,
                    fields = {
                        {
                            name = "🌊 Sea",
                            value = seaName,
                            inline = true,
                        },
                        {
                            name = "🆔 Job ID",
                            value = string.format("```%s```", tostring(game.JobId)),
                            inline = false,
                        },
                        {
                            name = "⚡ Direct Join Code:",
                            value = string.format("```lua\n%s\n```", joinScript),
                            inline = false,
                        },
                    },
                    footer = {
                        text = "Delta Blox Fruits Finder • Full Moon Detector",
                    },
                    timestamp = os.date("!%Y-%m-%dT%H:%M:%SZ"),
                }
            }
        }

        task.spawn(function()
            sendWebhook(Config.WebhookURL, payload, Utils)
        end)
    end
end

-- Notify Legendary Sword Dealer
function Notifier.NotifySwordDealer(dealerData, Config, Constants, Utils)
    local placeId = game.PlaceId
    local joinScript = Utils.GetJoinScript(placeId, game.JobId)

    if Config.NotifyInGame then
        Utils.Notify("⚔️ Legendary Sword Dealer!", "Legendary Sword Dealer is available in Sea 2!", 8)
    end
    if Config.SoundAlert then
        Utils.PlayAlertSound()
    end

    if Config.WebhookEnabled and Config.WebhookURL and Config.WebhookURL ~= "" then
        local payload = {
            username = "Delta Event Finder",
            content = "⚔️ **The Legendary Sword Dealer is in this server!**",
            embeds = {
                {
                    title = "⚔️ Legendary Sword Dealer detected in Sea 2",
                    description = "The dealer is selling one of the legendary swords (Shisui, Wando, Saddi)!",
                    color = Constants.SpecialColors.SwordDealer,
                    fields = {
                        {
                            name = "🆔 Job ID",
                            value = string.format("```%s```", tostring(game.JobId)),
                            inline = false,
                        },
                        {
                            name = "⚡ Main Account Join Code:",
                            value = string.format("```lua\n%s\n```", joinScript),
                            inline = false,
                        },
                    },
                    footer = {
                        text = "Delta Blox Fruits Finder • Sword Dealer",
                    },
                    timestamp = os.date("!%Y-%m-%dT%H:%M:%SZ"),
                }
            }
        }

        task.spawn(function()
            sendWebhook(Config.WebhookURL, payload, Utils)
        end)
    end
end

return Notifier
