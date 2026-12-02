# BagTags

A World of Warcraft addon (built for WoW Forever) that puts small icons in the corner of your bag and bank slots, so you can tell at a glance what each item is for.

<p align="center">
  <a href="https://www.curseforge.com/wow/addons/bag-tags"><img src="https://img.shields.io/badge/Download%20on-CurseForge-F16436?style=for-the-badge&logo=curseforge&logoColor=white" alt="Download on CurseForge" height="40"></a>
  <br>
  <a href="https://www.curseforge.com/wow/addons/bag-tags"><img src="https://img.shields.io/curseforge/dt/1846298?logo=curseforge&label=downloads&color=F16436" alt="CurseForge downloads"></a>
  <a href="https://github.com/nicolasbrugneaux/BagTags/releases/latest"><img src="https://img.shields.io/github/v/release/nicolasbrugneaux/BagTags?label=latest&logo=github" alt="Latest release"></a>
  <img src="https://img.shields.io/badge/WoW-Forever-8a6d3b" alt="WoW Forever">
  <img src="https://img.shields.io/github/license/nicolasbrugneaux/BagTags" alt="MIT License">
</p>

Listed on CurseForge as **Bag Tags**. You can also grab the zip from [GitHub Releases](https://github.com/nicolasbrugneaux/BagTags/releases/latest).

> **WoW Forever only.** BagTags is built and tested for the WoW Forever client. It is not supported on Retail, Classic Era, or other Classic versions, and won't load there. (The Retail addon called "BagTags" on CurseForge is a different project.)

When [Questie](https://github.com/Questie/Questie) is installed, BagTags uses its quest database (QuestieDB) to know which items your quests need, now or later.

## Tags

| Tag | Meaning |
|---|---|
| Quest in your log | Needed by a quest you're on right now |
| Starts a quest | Use it to pick up a quest you haven't done |
| Needed later | Needed by a quest, or a later step of a quest chain, you haven't reached yet |
| Unused quest item | Quest item no open quest needs: usually safe to destroy |
| Sellable on the AH | Coin badge on tradeable items that quests use (other players need them) |
| Equipment set | Item is in an equipment set; shows that set's own icon |
| Bind on Equip | Not bound yet, so it can still be traded |
| Junk | Grey items: the item icon itself is greyed out |

Hovering an item also lists its tags in the tooltip, with the reason: quest names (coloured by difficulty), set names, and so on.

## Install

Easiest: install **Bag Tags** with the CurseForge app, or from its [CurseForge page](https://www.curseforge.com/wow/addons/bag-tags). It keeps the addon up to date for you.

Manual: download `BagTags-vX.Y.Z-forever.zip` from [GitHub Releases](https://github.com/nicolasbrugneaux/BagTags/releases/latest) and extract it into your `_forever_/Interface/AddOns` folder, so that you have `Interface/AddOns/BagTags/BagTags.toc`.

From source: clone this repository into `Interface/AddOns/BagTags`, then add the libraries listed in `.pkgmeta` under `Libs/` (or download a release zip, which already includes them).

## Usage

- Minimap button: left-click opens the options, right-click pauses or resumes all tags.
- Options: Esc > Options > AddOns > BagTags, or `/bagtags`.
- `/bagtags why <item>`: explains why an item in your bags has (or doesn't have) a tag.
- `/bagtags toggle <tag>`, `/bagtags size <8-24>`, `/bagtags max <n>`, `/bagtags minimap`, `/bagtags pause`, `/bagtags help`.

## Development

Releases are built with the [BigWigs packager](https://github.com/BigWigsMods/packager), which reads `.pkgmeta` to fetch the libraries into `Libs/`. `Libs/` is not committed.

Bundled libraries (in release zips): LibStub, CallbackHandler-1.0, LibDataBroker-1.1, LibDBIcon-1.0. Each belongs to its own authors and keeps its own licence.

## License

BagTags' own code is released under the [MIT License](LICENSE).
