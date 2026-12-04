# Mail Bank (WoW Forever)

## Development has ended here. This addon moved to [petynkaddons-forever](https://github.com/kopfik/petynkaddons-forever).

**This repository is no longer updated. Download the current version from https://github.com/kopfik/petynkaddons-forever**

**All items from your mailbox in one window, like one big bag.**

Mail Bank is a World of Warcraft addon for the Forever client. When you open a mailbox, a window opens next to it with every item attached to every mail in your inbox, in one grid, like a bag. A click takes the item. No more opening mails one by one to find the one with the cloth in it.

---

**Project status:** Early version, before 0.1. It is used daily by the author and a few guild mates.

**Transparency:** Mail Bank is written entirely by AI. The original addon and documentation were produced with Claude. The grouped inbox and coin collection update was developed with Codex. The maintainer is not a programmer and did not write any of it by hand. His part was deciding what the addon should do, testing every change in the game and reporting what was wrong. The code is one Lua file, kept readable and commented so that anyone can check it.

**Credits:** The expiry marks, the sender in the tooltip, the money total and the grey C.O.D. / GM items follow the Bankbox addon by Siz.

**License:** [MIT](LICENSE)

---

## Contents

- [The idea in one minute](#the-idea-in-one-minute)
- [Install](#install)
- [Clicks](#clicks)
- [What you see in the window](#what-you-see-in-the-window)
- [Search](#search)
- [Your other characters' mail](#your-other-characters-mail)
- [It never pays and never deletes](#it-never-pays-and-never-deletes)
- [Chat commands](#chat-commands)
- [With Baganator](#with-baganator)
- [New version notice](#new-version-notice)
- [Questions and problems](#questions-and-problems)
- [Requirements](#requirements)

---

## The idea in one minute

1. You walk to a mailbox and open it.
2. Next to the mailbox, the **Mail Bank** window opens. It shows every item from all your mails at once.
3. **Left click** an item: that stack goes into your bags.
4. **Right click** an item: every stack of that item from all mails goes into your bags, one after another.
5. Choose **Category** to browse collapsible item groups, or **Mail** for one grid with similar items side by side.
6. Click **Collect coins** to take money from eligible letters in the current inbox. You can leave every attached item in the mail.

## Install

1. Download this repository (on the web page: Code / Download ZIP, then unpack it).
2. Copy the folder `MailBank` (the one with `MailBank.toc` inside) into `World of Warcraft/_forever_/Interface/AddOns/`.
3. Start the game.
4. On the character screen, under **AddOns**, check that Mail Bank is enabled.

The remembered inboxes and settings are stored by the game in `WTF/Account/<account>/SavedVariables/MailBank.lua`, not in the addon folder.

## Clicks

| Click | What it does |
|---|---|
| Left click | Takes that one stack. |
| Right click | Takes every stack of that item from all mails, one after another. It stops when your bags are full. |
| Shift + click | Links the item in chat, like in your bags. |
| Hover | Tooltip of the item, plus who sent it and how long the mail has left. |

Items only **move into your bags**. Nothing is used, equipped or sold.

## What you see in the window

- **Category** sorts stacks into sections such as Cloth and Gear. Click a heading to fold it. The addon remembers your view and folded sections.
- **Mail** puts attachments from all letters into one sorted grid. For example, two stacks of Blood Shards sit together even if Wool Cloth was mailed between them. Each stack keeps its own click target. Letters without attachments appear below the grid.
- **Item tiles** use each item's original artwork with a light crop, a thin quality border and a stack count. Hover a tile for the item details and sender.
- **Expiring mail** gets a red outline and a countdown when three days or less remain. A folded category still shows how many stacks are close to expiry.
- **Moving and scrolling.** Drag the Mail Bank title to move the window. It remembers separate positions at and away from a mailbox. A scrollbar appears inside the panel when the items need more room.
- **Grey items** come from cash-on-delivery (C.O.D.) or GM mails. They cannot be taken here, see [below](#it-never-pays-and-never-deletes).
- **The money total** at the bottom is the amount available to collect from eligible letters.
- **The Mail Bank tab** under the mailbox shows and hides the window. The choice is remembered, so if you hide it, it stays hidden next time too.

## Search

The search box looks in an item's **name**, its **type** and the **whole text of its tooltip**. So you can search for things like:

- `cloth`, `ore`, `potion`
- `crafting reagent`
- `use:` (everything with a "Use:" effect)
- `bind on equip`

Every word you type must match. Category view dims nonmatching stacks in place. Mail view filters the grid and also searches letter subjects and senders when available.

## Your other characters' mail

Every time a character opens its mailbox, Mail Bank remembers what was in it.

- The **drop-down** in the window's header switches to the remembered inbox of another character. This is **view only**, as it was when that character last opened its mailbox. You cannot take anything from there, of course.
- **`/mailbank`** opens the window **anywhere**, away from a mailbox. It then shows your own inbox as it was when you last opened a mailbox, also view only. Away from the mailbox the window can be dragged (the place is remembered) and Escape closes it.

Handy for "where did I send those herbs?" without walking to a mailbox on every character.

## It never pays and never deletes

Mail Bank is careful with your mail:

- It **never pays for anything**. Items from C.O.D. mails are shown grey and a click on them does nothing. To pay for one, open the mail in the game's inbox.
- Items from **GM mails** are grey too. Open those in the game's inbox.
- **Collect coins** takes money one letter at a time at your own open mailbox. It skips C.O.D. and GM mail, leaves attachments in place, and stops if a request fails or times out. The button is disabled in saved inboxes.
- It **never deletes or returns** a mail. A mail disappears only when you have taken everything out of it, and that is done by the game itself, as always.

## Chat commands

| Command | What it does |
|---|---|
| `/mailbank` | Opens or closes the window, also away from a mailbox (view only there). |
| `/mailbank size 42` | Sets the size of the item buttons (24 to 80, default 42). |
| `/mailbank forget` | Forgets the remembered inbox of the character chosen in the drop-down (for a character you deleted, for example). |

## With Baganator

Mail Bank works without any other addon. If you use the bag addon [Baganator](https://www.curseforge.com/wow/addons/baganator), you also get:

- a **Mail Bank button** at the top of Baganator's bag window, which opens Mail Bank anywhere;
- choosing a character in Baganator's **All Characters** list also switches an open Mail Bank window to that character.

## New version notice

When someone in your guild or in your group has a newer Mail Bank than you, you get one line in the chat, once per session:

```
Mail Bank: a newer version 1.2 is out (you have 1.1). Download it from https://github.com/kopfik/mailbank-forever
```

How it works: after login, Mail Bank tells its version number to the other copies of Mail Bank in your guild, and when you join a group also to those in it (party, raid), in a hidden addon message (players do not see these in the chat). Whoever has a newer one tells it back. Nothing is downloaded or installed by itself, the game does not let addons do that. You update the same way as you installed it.

This works only in a guild or a group, and only from version 1.1 on (in a group from version 1.2 on): older versions do not take part.

## Questions and problems

**The window does not open at the mailbox.**
Click the **Mail Bank** tab under the mailbox. You probably hid it last time.

**A right click stopped before taking everything.**
Your bags are full, or the item is unique and you already have one. Make room and right click again.

**Some items are grey and nothing happens when I click them.**
They are from a C.O.D. or GM mail. Open that mail in the game's inbox.

**Not all my mail is there.**
The game sends addons only the first 50 mails of the inbox. Take some, close the mailbox and open it again to see the rest.

## Requirements

- World of Warcraft, Forever client (interface 16001).
- No other addons or libraries. [Baganator](https://www.curseforge.com/wow/addons/baganator) is optional.
