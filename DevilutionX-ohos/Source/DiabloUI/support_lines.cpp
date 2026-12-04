#include <cstddef>

#include "DiabloUI/support_lines.h"
#include "utils/language.h"

namespace devilution {

// This page is the distribution notice for the HarmonyOS build. Two clauses of the
// engine's license make it mandatory rather than cosmetic: anyone who receives a copy
// must also receive those terms, and a modified copy must say prominently that it was
// modified. Every entry below is a translatable msgid, so the wording lives here in
// English and the Chinese text is carried in ohos/Lang/zh_CN_ohos.po.
//
// The first visible line is not in this array: UiSupportDialog() prepends the live
// product label, so the page cannot drift behind the build it ships with.
//
// Only components that are actually linked into the packaged libraries are listed.
// The engine's optional dependencies (SDL_audiolib, opus, vorbis, FLAC, discord,
// libsodium, ...) are not built for this platform, and no font file from fonts.mpq
// (Charis SIL, New Athena Unicode, Unifont) ships here, so none of them may be claimed.
//
// The Chinese glyphs come from the device's Noto Sans CJK SC. The attribution the OFL
// asks for is transcribed from that font itself -- name ID 0 is "2014-2021 Adobe" and
// name ID 7 says Noto is a Google trademark -- into
// ohos/Licenses/noto-sans-cjk-sc-notice.txt. Only the license body is reused from
// DevilutionX-ohos/Packaging/resources/LICENSE.OFL.txt, because that file's preamble
// declares the copyright of the Charis font, which is not the font used here.
const char *const SupportLines[] = {
	"",
	N_("Port author: Li Chen"),
	N_("	This project: github.com/IChuJianI/HDevilutionX"),
	"",
	N_("Upstream author: Diasurgical and the DevilutionX contributors"),
	N_("	Upstream project: github.com/diasurgical/devilutionX"),
	"",
	"",
	N_("This build modifies the DevilutionX source: it adds the OpenHarmony video, audio, input and save channels, the Chinese bitmap font pipeline and the full-screen presentation for PC."),
	"",
	"",
	N_("Original game files are not included"),
	N_("	This application ships no file from the retail game: no diabdat.mpq, no spawn.mpq, no patch_w.mpq. Sprites, voices, music, dungeons and saves are loaded from a copy of the game that you own."),
	N_("	It does carry what the upstream DevilutionX repository puts beside its source: widescreen interface and cutscene images, the item, monster and quest data tables, and bitmap font atlases. The upstream project distributes those under the license named below, while the artwork and wording they reproduce remain Blizzard's."),
	"",
	"",
	N_("License of this application"),
	N_("	The DevilutionX code in this build is covered by the Sustainable Use License, version 1.0, by Diasurgical: non-commercial use only, distribution must be free of charge, every recipient must receive a copy of those terms, and a modified copy must state that it was modified. The license text is included in this application package."),
	N_("	This application is distributed free of charge for non-commercial use. It is not sold, not bundled with paid services, and carries no advertising."),
	"",
	"",
	N_("Fonts"),
	N_("	The Chinese glyphs in the interface are bitmap atlases derived from Noto Sans CJK SC, copyright 2014-2021 Adobe; Noto is a trademark of Google Inc. The atlases are licensed under the SIL Open Font License 1.1: the font may be used, studied, copied and modified, but may not be sold by itself, and every copy must keep this notice and the license text. The full license text is included in this application package."),
	"",
	"",
	N_("Third-party components"),
	N_("	DevilutionX - Sustainable Use License 1.0 - the DevilutionX authors"),
	N_("	SDL 3 - zlib license - Sam Lantinga and contributors"),
	N_("	SDL3_mixer - zlib license - Sam Lantinga and contributors"),
	N_("	SDL3_image - zlib license - Sam Lantinga and contributors"),
	N_("	libpng - libpng License - The PNG Reference Library Authors"),
	N_("	Lua 5.4 - MIT license - Lua.org, PUC-Rio"),
	N_("	fmt - MIT license - Victor Zverovich and {fmt} contributors"),
	N_("	SheenBidi - Apache License 2.0 - Muhammad Tayyab Akram"),
	N_("	mpqfs - MIT license - mpqfs contributors"),
	N_("	bzip2 - bzip2 License - Julian R Seward"),
	N_("	libsmackerdec - GNU Lesser General Public License 2.1 or later - Barry Duncan"),
	N_("	sol2 - MIT license - Rapptz, ThePhD and contributors"),
	N_("	magic_enum - MIT license - Daniil Goncharov"),
	N_("	unordered_dense - MIT license - Martin Leitner-Ankerl"),
	N_("	PicoSHA2 - MIT license - okdshin"),
	N_("	tl::expected - CC0 1.0 Universal - Sy Brand"),
	N_("	dr_mp3 - public domain or MIT-0 - Joshua Atkinson"),
	N_("	zlib - zlib license - Jean-loup Gailly and Mark Adler, supplied by the system runtime"),
	N_("	libc++ - Apache License 2.0 with LLVM exception - the LLVM Project"),
	"",
	"",
	N_("Disclaimer"),
	N_("	Diablo - Copyright (c) 1996 Blizzard Entertainment, Inc. All rights reserved. Diablo and Blizzard Entertainment are trademarks or registered trademarks of Blizzard Entertainment, Inc. in the U.S. and/or other countries."),
	N_("	This application and any of its maintainers are in no way associated with or endorsed by Blizzard Entertainment."),
	"",
};

const std::size_t SupportLinesSize = sizeof(SupportLines) / sizeof(SupportLines[0]);

} // namespace devilution
