PORTNAME=	freebsd-x
# Set, with GH_TUPLE, by packaging/ports/update.sh: the project version and
# the date of the newest commit pinned, so each snapshot is an upgrade.
DISTVERSION=	1.0.0.202612281941
CATEGORIES=	x11-wm wayland
# FreeBSD-X's own ffmpeg, without its GPL parts: files/mkffmpeg.sh makes it and
# checks it; and its own llama.cpp, with code for each kind of processor, which
# files/mkllama.sh makes. The scripts and versions are packaging's (update.sh).
MASTER_SITES=	https://ffmpeg.org/releases/:ffmpeg \
		https://github.com/ggml-org/llama.cpp/archive/refs/tags/${LLAMA_VERSION}.tar.gz?dummy=/:llama
DISTFILES=	ffmpeg-${FFMPEG_VERSION}.tar.xz:ffmpeg \
		llama.cpp-${LLAMA_VERSION}.tar.gz:llama
EXTRACT_ONLY=	${_DISTFILES:Nffmpeg-*:Nllama.cpp-*}

MAINTAINER=	freebsd-x@users.noreply.github.com
COMMENT=	Desktop for FreeBSD: compositor, shell, toolkit and apps
WWW=		https://github.com/freebsd-x

LICENSE=	MIT OFL11 LGPL21+
LICENSE_COMB=	multi
LICENSE_FILE_MIT=	${WRKSRC}/build/LICENSE

ONLY_FOR_ARCHS=	amd64
ONLY_FOR_ARCHS_REASON=	the compositor and xdrm are only developed and tested on amd64

# (Both install bin/startx.)
CONFLICTS_INSTALL=	xinit

DATADIR=	${PREFIX}/share/freebsdx

BUILD_DEPENDS=	cmake:devel/cmake-core \
		glslc:graphics/shaderc \
		gmake:devel/gmake \
		nasm:devel/nasm \
		v4l_compat>0:multimedia/v4l_compat \
		vulkan-headers>0:graphics/vulkan-headers \
		wayland-protocols>=1.15:graphics/wayland-protocols \
		wayland-scanner:graphics/wayland
RUN_DEPENDS=	mesa-dri>0:graphics/mesa-dri \
		noto-basic>0:x11-fonts/noto-basic \
		noto-emoji>0:x11-fonts/noto-emoji \
		noto-sans-kr>0:x11-fonts/noto-sans-kr
LIB_DEPENDS=	libcurl.so:ftp/curl \
		libdav1d.so:multimedia/dav1d \
		libdrm.so:graphics/libdrm \
		libfontconfig.so:x11-fonts/fontconfig \
		libfreetype.so:print/freetype2 \
		libharfbuzz.so:print/harfbuzz \
		libinput.so:x11/libinput \
		libopenh264.so:multimedia/openh264 \
		libopus.so:audio/opus \
		libpdfium.so:graphics/pdfium \
		libpng16.so:graphics/png \
		libsqlite3.so:databases/sqlite3 \
		libudev.so:devel/libudev-devd \
		libvulkan.so:graphics/vulkan-loader \
		libwayland-server.so:graphics/wayland \
		libwebp.so:graphics/webp \
		libwhisper.so:audio/whisper.cpp \
		libxkbcommon.so:x11/libxkbcommon

USES=		gl jpeg meson pkgconfig python:build ssl
USE_GL=		egl gbm glesv2
USE_LDCONFIG=	yes

SUB_FILES=	pkg-message

# No unit tests in the package, and no automagic dependency on gtest; voice
# input (whisper.cpp) always, so every package's Assistant can listen. The helper
# for shared folders needs Samba: it's a port of its own, net/freebsd-x-shares.
MESON_ARGS=	-Dtests=disabled -Dvoice=enabled -Dwindows_shares=disabled \
		-Dffmpeg=${WRKDIR}/ffmpeg-own -Dllama=${WRKDIR}/llama-own

FFMPEG_VERSION=	9.0.2
LLAMA_VERSION=	b10975

# The platform is one meson build over many repos, laid out as the manifest
# (github.com/freebsd-x/manifest) lays them out; the root meson.build and
# meson.options come from the build repo, as repo's linkfile puts them.
USE_GITHUB=	nodefault
# BEGIN GH_TUPLE (update.sh)
GH_TUPLE=	freebsd-x:protocol:32bea66c86cd:protocol/include \
		freebsd-x:xserver:18735fd1548f:xserver/core/xserver \
		freebsd-x:wayland-bridge:4159e571e1ed:wayland_bridge/core/wayland-bridge \
		freebsd-x:xkit:24f4113125af:xkit/sdk/xkit \
		freebsd-x:xrender:e756b5209f2c:xrender/sdk/xrender \
		freebsd-x:xweb:57fb4b5f54f6:xweb/sdk/xweb \
		freebsd-x:x2d:4b628acdc0d7:x2d/sdk/x2d \
		freebsd-x:x3d:1f54dae9697b:x3d/sdk/x3d \
		freebsd-x:xgame:e982b1e559cd:xgame/sdk/xgame \
		freebsd-x:xshell:0836c3eca432:xshell/core/xshell \
		freebsd-x:xlogin:9356cfa81d6f:xlogin/core/xlogin \
		freebsd-x:lockscreen:e7693a1ab3b0:lockscreen/core/lockscreen \
		freebsd-x:xdrm:513af7baaa9d:xdrm/kernel/xdrm \
		freebsd-x:xtfs:6d1dc73692a6:xtfs/kernel/xtfs \
		freebsd-x:AppManager:938669cfa8d2:appmanager/apps/AppManager.xapp \
		freebsd-x:Archive:8e8c05b6da66:archive/apps/Archive.xapp \
		freebsd-x:Assistant:372582f83b15:assistant/apps/Assistant.xapp \
		freebsd-x:Browser:2cb52d27bb2f:browser/apps/Browser.xapp \
		freebsd-x:Calculator:b06d1d6810f0:calculator/apps/Calculator.xapp \
		freebsd-x:Calendar:bb21e76d9844:calendar/apps/Calendar.xapp \
		freebsd-x:Camera:5549b98a54f6:camera/apps/Camera.xapp \
		freebsd-x:Clock:61bfd2004d3b:clock/apps/Clock.xapp \
		freebsd-x:Code:25347c376d38:code/apps/Code.xapp \
		freebsd-x:ColorPicker:ca6c1294ac39:colorpicker/apps/ColorPicker.xapp \
		freebsd-x:Contacts:6ac7262113ba:contacts/apps/Contacts.xapp \
		freebsd-x:DemoApp:b03a259b9514:demoapp/apps/DemoApp.xapp \
		freebsd-x:DiskManager:8365e5f58c41:diskmanager/apps/DiskManager.xapp \
		freebsd-x:Files:73dec877ae55:files/apps/Files.xapp \
		freebsd-x:FontManager:25ff72ff4206:fontmanager/apps/FontManager.xapp \
		freebsd-x:GpuDemo:255262fdddc8:gpudemo/apps/GpuDemo.xapp \
		freebsd-x:ImageViewer:9480e56d0ecc:imageviewer/apps/ImageViewer.xapp \
		freebsd-x:Installer:68cd9a33fc1f:installer/apps/Installer.xapp \
		freebsd-x:Mail:5cd502305bb8:mail/apps/Mail.xapp \
		freebsd-x:Maps:9ad3ad18848b:maps/apps/Maps.xapp \
		freebsd-x:MusicPlayer:51d2149ee200:musicplayer/apps/MusicPlayer.xapp \
		freebsd-x:Notes:f380cdd5ca8b:notes/apps/Notes.xapp \
		freebsd-x:PDFViewer:c2059fce2223:pdfviewer/apps/PDFViewer.xapp \
		freebsd-x:Recovery:f4ced0934da2:recovery/apps/Recovery.xapp \
		freebsd-x:Scene3D:ad4935458c17:scene3d/apps/Scene3D.xapp \
		freebsd-x:Settings:812a1c8af30c:settings/apps/Settings.xapp \
		freebsd-x:TaskManager:a7dcd36ded14:taskmanager/apps/TaskManager.xapp \
		freebsd-x:Terminal:398c2463b76c:terminal/apps/Terminal.xapp \
		freebsd-x:TextEditor:dccaca9d5fbb:texteditor/apps/TextEditor.xapp \
		freebsd-x:VideoPlayer:f1435fda778a:videoplayer/apps/VideoPlayer.xapp \
		freebsd-x:Weather:f0d1be3f3025:weather/apps/Weather.xapp \
		freebsd-x:Welcome:562d5cb4b634:welcome/apps/Welcome.xapp \
		freebsd-x:tools:96a0b55ad697:tools/tools \
		freebsd-x:scripts:2de5591e8c12:scripts/scripts \
		freebsd-x:build:dbf5aab9ef9c:build/build
# END GH_TUPLE

post-extract:
	${LN} -sf build/meson.build ${WRKSRC}/meson.build
	${LN} -sf build/meson.options ${WRKSRC}/meson.options

# (With its archive already there, nothing is fetched.)
pre-configure:
	@${MKDIR} ${WRKDIR}/ffmpeg ${WRKDIR}/ffmpeg-own
	${LN} -sf ${_DISTDIR}/ffmpeg-${FFMPEG_VERSION}.tar.xz ${WRKDIR}/ffmpeg/
	${SETENV} ${MAKE_ENV} ${SH} ${FILESDIR}/mkffmpeg.sh -w ${WRKDIR}/ffmpeg \
		-o ${WRKDIR}/ffmpeg-own -j ${MAKE_JOBS_NUMBER}
	@${MKDIR} ${WRKDIR}/llama ${WRKDIR}/llama-own
	${LN} -sf ${_DISTDIR}/llama.cpp-${LLAMA_VERSION}.tar.gz ${WRKDIR}/llama/
	${SETENV} ${MAKE_ENV} ${SH} ${FILESDIR}/mkllama.sh -w ${WRKDIR}/llama \
		-o ${WRKDIR}/llama-own -j ${MAKE_JOBS_NUMBER}

post-install:
	# The boot services; freebsdx's own rc.d still starts the old xserver.
.for svc in xsessiond xblued freebsdx_started freebsdx_wifi
	${INSTALL_SCRIPT} ${WRKSRC}/core/xserver/rc.d/${svc} \
		${STAGEDIR}${PREFIX}/etc/rc.d/${svc}
.endfor
	@${MKDIR} ${STAGEDIR}/var/db/xblued
	# The system log: the desktop's events and xsessiond, in /var/log/freebsdx.log.
	@${MKDIR} ${STAGEDIR}${PREFIX}/etc/syslog.d ${STAGEDIR}${PREFIX}/etc/newsyslog.conf.d
	${INSTALL_DATA} ${WRKSRC}/core/xserver/syslog/freebsdx.conf \
		${STAGEDIR}${PREFIX}/etc/syslog.d/freebsdx.conf
	${INSTALL_DATA} ${WRKSRC}/core/xserver/syslog/newsyslog-freebsdx.conf \
		${STAGEDIR}${PREFIX}/etc/newsyslog.conf.d/freebsdx.conf
	# The FreeBSD releases a computer may be moved to, and the boot menu's Recovery
	# for the installer (both packaging's own: update.sh).
	@${MKDIR} ${STAGEDIR}${DATADIR}/boot
	${INSTALL_DATA} ${FILESDIR}/freebsd-releases ${STAGEDIR}${DATADIR}/freebsd-releases
	${INSTALL_DATA} ${FILESDIR}/local.lua ${STAGEDIR}${DATADIR}/boot/local.lua

.include <bsd.port.mk>
