# 第三方来源

## 项目来源

- 沧菱城（Cangling City）：c585860。
- 官方源码：https://github.com/c585860/cangling-city
- 交流 QQ 群：1001568760。

## CCB / Cataclysm

本项目的贴图来源和部分功能设计参考 Cataclysm-Cleanwater-Bomb（CCB）及其上游 Cataclysm: Dark Days Ahead。

- CCB：https://github.com/CrimsonCrossBunker/Cataclysm-Cleanwater-Bomb
- CDDA：https://github.com/CleverRaven/Cataclysm-DDA
- 原项目中适用的 CC BY-SA 3.0 许可：https://creativecommons.org/licenses/by-sa/3.0/

来自上述项目的内容仍属于原作者，保留原许可及署名，不因收入本仓库而改变。

## 美术素材

- `art/undead_people/` 来自 CCB 的 `gfx/MSX++UndeadPeopleEdition/`，保留原始 `tileset.txt`。该文件列出 MSXotto+、UltiCa 和 Dungeon Crawl: Stone Soup 等素材来源，其中标明的 DCSS 素材使用 CC0。
- `art/ultica.png` 及 `art/streets.png` 中的部分图块来自 UltiCa 贡献者，另有来自上述 Undead People 图集的室内图块。历史图集经过裁切、组合及重排，提取方式见 `art/extract_streets.py`。
- 原素材源目录及贡献记录：https://github.com/I-am-Erk/CDDA-Tilesets/tree/master/gfx
- DCSS 素材来源：https://github.com/crawl/tiles
- 完整的本项目素材说明见 [art/CREDITS.md](art/CREDITS.md)。

## 字体

`art/fonts/SarasaFixedSC-Regular.ttf` 取自 Sarasa Gothic **1.0.44** 官方发布包 `SarasaFixed-TTF-1.0.44.7z` 中的 `SarasaFixedSC-Regular.ttf`，仓库只收录这一份 Regular 字重。

- 发布页：https://github.com/be5invis/Sarasa-Gothic/releases/tag/v1.0.44
- 字体内名称：`Sarasa Fixed SC`，字重 `Regular`，版本 `Version 1.0.44; ttfautohint (v1.8.4)`。
- `Fixed` 为无连字等宽版本，`SC` 对应简体中文字形集；变体说明见 https://github.com/be5invis/Sarasa-Gothic/blob/main/README.zh_CN.md
- 校验值：发布包 `SarasaFixed-TTF-1.0.44.7z` 为 `0288e7067fca2d8e305685076e2bbab7b03e41cb9e08486154fd8cb7efbcd62b`，随仓库的 TTF 为 `5FB60C1A0DD5648CA9B0FA121FD83DE068D7C1792E4EC52A0F0CB2762A2DCC29`（均为 SHA-256）。
- 许可：SIL Open Font License, Version 1.1。以下为 1.0.44 发布时随字体附带的完整许可全文。

```text
Copyright (c) 2015-2025, Renzhi Li (aka. Belleve Invis, belleve@typeof.net).
Portions Copyright (c) 2016 The Inter Project Authors.
Portions Copyright (c) 2014-2021 Adobe Systems Incorporated (http://www.adobe.com/), with Reserved Font Name 'Source'.
Portions Copyright (c) 2012 Google Inc.

This Font Software is licensed under the SIL Open Font License, Version 1.1.

This license is copied below, and is also available with a FAQ at:
http://scripts.sil.org/OFL

--------------------------


SIL Open Font License v1.1
====================================================


Preamble
----------

The goals of the Open Font License (OFL) are to stimulate worldwide
development of collaborative font projects, to support the font creation
efforts of academic and linguistic communities, and to provide a free and
open framework in which fonts may be shared and improved in partnership
with others.

The OFL allows the licensed fonts to be used, studied, modified and
redistributed freely as long as they are not sold by themselves. The
fonts, including any derivative works, can be bundled, embedded,
redistributed and/or sold with any software provided that any reserved
names are not used by derivative works. The fonts and derivatives,
however, cannot be released under any other type of license. The
requirement for fonts to remain under this license does not apply
to any document created using the fonts or their derivatives.


Definitions
-------------

`"Font Software"` refers to the set of files released by the Copyright
Holder(s) under this license and clearly marked as such. This may
include source files, build scripts and documentation.

`"Reserved Font Name"` refers to any names specified as such after the
copyright statement(s).

`"Original Version"` refers to the collection of Font Software components as
distributed by the Copyright Holder(s).

`"Modified Version"` refers to any derivative made by adding to, deleting,
or substituting -- in part or in whole -- any of the components of the
Original Version, by changing formats or by porting the Font Software to a
new environment.

`"Author"` refers to any designer, engineer, programmer, technical
writer or other person who contributed to the Font Software.


Permission & Conditions
------------------------

Permission is hereby granted, free of charge, to any person obtaining
a copy of the Font Software, to use, study, copy, merge, embed, modify,
redistribute, and sell modified and unmodified copies of the Font
Software, subject to the following conditions:

1. Neither the Font Software nor any of its individual components,
   in Original or Modified Versions, may be sold by itself.

2. Original or Modified Versions of the Font Software may be bundled,
   redistributed and/or sold with any software, provided that each copy
   contains the above copyright notice and this license. These can be
   included either as stand-alone text files, human-readable headers or
   in the appropriate machine-readable metadata fields within text or
   binary files as long as those fields can be easily viewed by the user.

3. No Modified Version of the Font Software may use the Reserved Font
   Name(s) unless explicit written permission is granted by the corresponding
   Copyright Holder. This restriction only applies to the primary font name as
   presented to the users.

4. The name(s) of the Copyright Holder(s) or the Author(s) of the Font
   Software shall not be used to promote, endorse or advertise any
   Modified Version, except to acknowledge the contribution(s) of the
   Copyright Holder(s) and the Author(s) or with their explicit written
   permission.

5. The Font Software, modified or unmodified, in part or in whole,
   must be distributed entirely under this license, and must not be
   distributed under any other license. The requirement for fonts to
   remain under this license does not apply to any document created
   using the Font Software.



Termination
-----------

This license becomes null and void if any of the above conditions are
not met.


    DISCLAIMER

    THE FONT SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND,
    EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO ANY WARRANTIES OF
    MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT
    OF COPYRIGHT, PATENT, TRADEMARK, OR OTHER RIGHT. IN NO EVENT SHALL THE
    COPYRIGHT HOLDER BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY,
    INCLUDING ANY GENERAL, SPECIAL, INDIRECT, INCIDENTAL, OR CONSEQUENTIAL
    DAMAGES, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING
    FROM, OUT OF THE USE OR INABILITY TO USE THE FONT SOFTWARE OR FROM
    OTHER DEALINGS IN THE FONT SOFTWARE.
```

## 开发依赖

Godot 引擎是外部依赖。随仓库附带的 `third_party/godot-cpp/` 来自提交 `e83fd0904c13356ed1d4c3d09f8bb9132bdc6b77`，保留原始 MIT 许可 `LICENSE.md`。其作者、许可及源码见各自项目：

- https://github.com/godotengine/godot
- https://github.com/godotengine/godot-cpp
