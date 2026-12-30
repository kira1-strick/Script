# 🍎 Redz Style Blox Fruits Finder & Server Hopper (Delta Mobile Edition)

A server-scanning and tracking script for **Roblox - Blox Fruits**, optimized to run on Android and iOS through **Delta Executor** (also supporting emulators and PC).

The interface is inspired by the look and user experience of popular scripts such as **Redz Hub** and **Quantum Hub**. It includes a draggable floating icon and flexible on/off toggles.

---

## ⚠️ Important Safety Warning and Disclaimer

> **Important warning:**
> - Using third-party software and scripts in Roblox may violate the official **Roblox Terms of Use**.
> - Using scripts may result in a temporary or permanent **account ban** or loss of in-game data.
> - **Safer approach:** Do not use your primary account for scanning or random server hopping. The secondary-account scanning approach described below may reduce the risk to your main account, but it does not eliminate that risk.
> - The developer and repository are not responsible for misuse or for penalties imposed by Roblox or the game developers.

---

## ✨ Main Features

1. **🚀 Smart Server Hopper:**
   - Retrieves public game server lists through the Roblox Games API.
   - Uses an `Anti-Repeat Cache` to avoid joining the same server more than once.
   - Automatically avoids full or nearly empty servers.
   - Supports stopping server hopping as soon as a rare target is found (`Auto Stay On Find`).

2. **🍇 Spawned Fruit Detector:**
   - Scans map folders and detects fruits spawned on the ground.
   - Includes fruit filters:
     - **Rare and Mythical fruits:** Kitsune, Dragon, Leopard, Dough, Portal, Buddha, and others.
     - **All Fruits:** From the lowest to the highest rarity.
   - Displays the fruit name, rarity, price, and distance from the player in meters.
   - Provides a teleport button for moving directly to a detected fruit.

3. **👑 Boss and Elite Hunter Detector:**
   - Detects Elite Pirates in Sea 3: **Urban**, **Deandre**, and **Diablo**.
   - Detects raid bosses and special-event bosses, including **rip_indra**, **Dough King**, **Cake Prince**, **Darkbeard**, **Soul Reaper**, **Cursed Captain**, and **Order (Law)**.
   - Displays the boss's remaining health percentage and location, with a teleport button.

4. **🏝️ Mirage Island and Full Moon Detector:**
   - Detects Mirage Island and Kitsune Island. These checks are disabled by default to reduce scanning overhead and can be enabled from the interface.
   - Detects the 100% Full Moon phase to help with Race V4-related activities.

5. **🗡️ Legendary Sword Dealer Detector:**
   - Detects the Legendary Sword Dealer in Sea 2 when the dealer spawns.

6. **📡 Discord Webhook Integration:**
   - Sends rich Discord embeds with colors corresponding to the detected fruit or boss.
   - Notifications include:
     - Fruit or boss names and details.
     - Sea number (Sea 1, 2, or 3) and player count.
     - Server identifier (`JobId`).
     - A ready-to-copy join code for opening the same server.

---

## ❓ What Is a Discord Webhook?

A **Webhook** is a private URL that you create for a channel on your Discord server. When the script has this URL, it can send messages and alerts to that channel automatically, without needing your Discord email or password.

### Create a Webhook

1. Open Discord on your phone or computer and select your server (or create a server).
2. Open the text channel where you want to receive alerts, such as `#fruit-alerts`:
   - Select **Edit Channel**.
   - Open **Integrations**, then select **Webhooks**.
   - Select **New Webhook**.
3. Rename the webhook if you like (for example, *Blox Fruits Alerts*), then select **Copy Webhook URL**.
4. Add the URL to the script:
   - Paste it into the Webhook field in the script interface and enable it, or
   - Set `WebhookURL = "YOUR_URL_HERE"` in `src/config.lua`.
   - Use **🧪 Send Test Message** to check whether the message reaches your Discord channel.

---

## 📲 Installation and Setup with Delta Executor (Mobile)

1. Open **Delta Executor** on your Android or iOS device.
2. Open **Roblox** and join a **Blox Fruits** server (Sea 1, 2, or 3).
3. After the Delta icon appears, open its script editor (**Script Hub / Code Editor**).
4. Run the script using one of the following methods.

### Method 1: Direct Loader (Recommended)

Copy the following line into Delta and select **Execute**:

```lua
loadstring(game:HttpGet("https://raw.githubusercontent.com/slam27893-del/Script/main/bundle.lua"))()
```

> 💡 **Note:** The script is designed to handle repeated execution. Running it again removes the previous interface and background tasks before starting a fresh instance. A restart notification should appear.

### Method 2: Copy the Complete Script (Offline Standalone)

- Open `bundle.lua` in this repository.
- Copy the entire file into Delta and select **Execute**.

> A floating red circular icon with an apple symbol 🍎 should appear on your phone. It is 52×52 pixels and can be dragged around the screen. Tap it to show or hide the interface. The window can also be dragged using its title bar.

### Method 3: Modular Loader (Optional)

```lua
loadstring(game:HttpGet("https://raw.githubusercontent.com/slam27893-del/Script/main/main.lua"))()
```

This method loads the files in `src/**` separately. If a module cannot be loaded, it falls back to `bundle.lua`.

---

## 🆕 Delta Mobile Interface Update (Version 2.0)

The following interface changes are included for Android and iOS devices:

| Change | Details |
| :--- | :--- |
| 🧠 **Safer GUI parenting** | Uses `gethui()` as the first option for parenting the `ScreenGui`. If unavailable or blocked, it falls back to `CoreGui`, then to `Players.LocalPlayer.PlayerGui`. |
| 🥇 **Display above game buttons** | Sets `DisplayOrder = 999999` and `IgnoreGuiInset = true`; the floating button uses `ZIndex = 1000`. |
| 📱 **Responsive mobile sizing** | The main window is 440×285 with automatic scaling for smaller screens. The 52×52 floating icon supports touch dragging. |
| 🔄 **Repeated execution handling** | Running the script again removes the previous interface, background tasks, and connections before starting a new instance. |

> Technical note: The repository includes both the standalone `bundle.lua` and modular files under `src/**`. The original project documentation reports syntax checks and interface simulations; this translation does not independently verify runtime compatibility with Roblox or any executor.

---

## 🎯 Secondary Account and Main Account Workflow

Using a separate account for scanning may help keep your primary account out of the scanning process, but it does **not** make script use risk-free or prevent account enforcement.

```text
[ Secondary device or emulator ]                 [ Main gaming device ]
             |                                                |
     Secondary account                                 Main account
             |                                                |
   Scan servers with Auto Hop                       Play normally
             |                                                |
    A target is detected                                      |
             |                                                |
   Stop hopping and send a Discord alert with the JobId       |
             |                                                |
   Keep the server available                      Join the same server if appropriate
```

### Joining a Specific Server

A notification or the copied join code may contain a server identifier. The original documentation shows an example similar to:

```lua
game:GetService("TeleportService"):TeleportToPlaceInstance(7449423635, "SERVER_JOBID", game.Players.LocalPlayer)
```

Use of third-party executors or scripts may violate Roblox rules and can put an account at risk. Do not treat this example as a guarantee of safe access.

---

## 📂 Repository Structure

```text
slam27893-del/Script/
├── bundle.lua               # Complete standalone script for Delta
├── main.lua                 # Main entry point and modular loader
├── README.md                # Project documentation
└── src/
    ├── config.lua           # Webhook, filters, delays, and other settings
    ├── core/
    │   ├── constants.lua    # Fruit and boss data, prices, and place IDs
    │   └── utils.lua        # HTTP requests, clipboard, touch dragging, and notifications
    └── modules/
        ├── detector.lua     # Fruit, boss, Mirage, Full Moon, and sword dealer detection
        ├── hop.lua          # Server hopping and repeat prevention
        ├── notifier.lua     # Discord embeds and in-game notifications
        └── ui.lua           # Touch-friendly user interface
```

---

## ⚙️ Configuration Options

Edit `src/config.lua` to configure the following options:

| Setting | Default | Description |
| :--- | :---: | :--- |
| `WebhookURL` | `""` | Your Discord Webhook URL |
| `WebhookEnabled` | `false` | Enable Discord notifications (may be enabled automatically when a URL is entered) |
| `FruitFilter` | `"RareOnly"` | Detection mode: `"RareOnly"` or `"All"` |
| `MinFruitRarity` | `4` | Minimum fruit rarity (4 = Legendary and Mythical) |
| `DetectEliteBosses` | `true` | Detect Elite Bosses (Urban, Deandre, Diablo) in Sea 3 |
| `DetectRaidBosses` | `true` | Detect raid bosses (rip_indra, Dough King, Darkbeard, etc.) |
| `DetectMirageIsland` | `false` | Detect Mirage Island (disabled by default to reduce scanning overhead) |
| `DetectFullMoon` | `false` | Detect 100% Full Moon (disabled by default to reduce scanning overhead) |
| `DetectSwordDealer` | `true` | Detect the Legendary Sword Dealer in Sea 2 |
| `AutoHop` | `false` | Automatically hop between servers |
| `HopDelay` | `5` | Seconds to scan a server before moving to the next one |
| `AutoStayOnFind` | `true` | Stop hopping immediately when a rare target is found |
| `AutoTeleport` | `false` | Teleport directly to a fruit or boss inside the server |

---

## 🛠️ Executor Compatibility

The original README lists the following executors as supported. Compatibility may change with Roblox updates and executor changes; this has not been independently tested as part of the translation.

- Delta Executor (Mobile Android / iOS)
- Fluxus Mobile
- Codex Mobile
- Wave / Synapse Z / Solara (PC)

---

## 📜 License

This project is intended for educational purposes and for exploring Roblox game scripting and the Luau language. Use it at your own risk and follow fair-play rules.
