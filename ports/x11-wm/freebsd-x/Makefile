PORTNAME=	freebsd-x
# Set, with GH_TUPLE, by packaging/ports/update.sh: the project version and
# the date of the newest commit pinned, so each snapshot is an upgrade.
DISTVERSION=	1.0.0.202612142342
CATEGORIES=	x11-wm wayland

MAINTAINER=	freebsd-x@users.noreply.github.com
COMMENT=	Desktop for FreeBSD: compositor, shell, toolkit and apps
WWW=		https://github.com/freebsd-x

LICENSE=	MIT
LICENSE_FILE=	${WRKSRC}/build/LICENSE

ONLY_FOR_ARCHS=	amd64
ONLY_FOR_ARCHS_REASON=	the compositor and xdrm are only developed and tested on amd64

BUILD_DEPENDS=	glslc:graphics/shaderc \
		vulkan-headers>0:graphics/vulkan-headers \
		wayland-protocols>=1.15:graphics/wayland-protocols \
		wayland-scanner:graphics/wayland
RUN_DEPENDS=	noto-basic>0:x11-fonts/noto-basic \
		noto-emoji>0:x11-fonts/noto-emoji
LIB_DEPENDS=	libavcodec.so:multimedia/ffmpeg \
		libcups.so:print/cups \
		libcurl.so:ftp/curl \
		libdrm.so:graphics/libdrm \
		libfontconfig.so:x11-fonts/fontconfig \
		libfreetype.so:print/freetype2 \
		libharfbuzz.so:print/harfbuzz \
		libinput.so:x11/libinput \
		libpng16.so:graphics/png \
		libpoppler-cpp.so:graphics/poppler \
		libpoppler.so:graphics/poppler \
		libudev.so:devel/libudev-devd \
		libvulkan.so:graphics/vulkan-loader \
		libwayland-server.so:graphics/wayland \
		libxkbcommon.so:x11/libxkbcommon

USES=		gl jpeg meson pkgconfig python:build ssl
USE_GL=		egl gbm glesv2
USE_LDCONFIG=	yes

# No unit tests in the package, and no automagic dependency on gtest.
MESON_ARGS=	-Dtests=disabled

# The platform is one meson build over many repos, laid out as the manifest
# (github.com/freebsd-x/manifest) lays them out; the root meson.build and
# meson.options come from the build repo, as repo's linkfile puts them.
USE_GITHUB=	nodefault
# BEGIN GH_TUPLE (update.sh)
GH_TUPLE=	freebsd-x:protocol:d65c4f3e44e4:protocol/include \
		freebsd-x:xserver:c944336c8d65:xserver/core/xserver \
		freebsd-x:wayland-bridge:76b5de13e27c:wayland_bridge/core/wayland-bridge \
		freebsd-x:xkit:874333ecfe59:xkit/sdk/xkit \
		freebsd-x:xrender:ade0ff3bab32:xrender/sdk/xrender \
		freebsd-x:xweb:6f954680e9de:xweb/sdk/xweb \
		freebsd-x:xshell:16a7c063940f:xshell/core/xshell \
		freebsd-x:xlogin:2613834297d8:xlogin/core/xlogin \
		freebsd-x:lockscreen:5e246f9247f7:lockscreen/core/lockscreen \
		freebsd-x:xdrm:e2f28a803b76:xdrm/kernel/xdrm \
		freebsd-x:AppManager:2c4a2c2f8b31:appmanager/apps/AppManager.xapp \
		freebsd-x:Archive:22e8f51efd11:archive/apps/Archive.xapp \
		freebsd-x:Browser:b31d8e826b34:browser/apps/Browser.xapp \
		freebsd-x:Calculator:c3dbacfc1720:calculator/apps/Calculator.xapp \
		freebsd-x:Calendar:58b5d3534d15:calendar/apps/Calendar.xapp \
		freebsd-x:Camera:4a8e2ee378f3:camera/apps/Camera.xapp \
		freebsd-x:ColorPicker:97bab987aba6:colorpicker/apps/ColorPicker.xapp \
		freebsd-x:Contacts:5c0959ff10c0:contacts/apps/Contacts.xapp \
		freebsd-x:DemoApp:758bb475167b:demoapp/apps/DemoApp.xapp \
		freebsd-x:DiskManager:132cd043f236:diskmanager/apps/DiskManager.xapp \
		freebsd-x:Files:8bf0f24fca1c:files/apps/Files.xapp \
		freebsd-x:FontManager:134b99aceb4b:fontmanager/apps/FontManager.xapp \
		freebsd-x:GpuDemo:aebca808d221:gpudemo/apps/GpuDemo.xapp \
		freebsd-x:ImageViewer:cd3e522c2c23:imageviewer/apps/ImageViewer.xapp \
		freebsd-x:Mail:ef343ad56c49:mail/apps/Mail.xapp \
		freebsd-x:Maps:8b705597b4b0:maps/apps/Maps.xapp \
		freebsd-x:MusicPlayer:bcc434dc1bba:musicplayer/apps/MusicPlayer.xapp \
		freebsd-x:Notes:4cabe38e5972:notes/apps/Notes.xapp \
		freebsd-x:PDFViewer:212f27433a82:pdfviewer/apps/PDFViewer.xapp \
		freebsd-x:Settings:ce4915a6834b:settings/apps/Settings.xapp \
		freebsd-x:TaskManager:df54580cc696:taskmanager/apps/TaskManager.xapp \
		freebsd-x:Terminal:3cabe20f1594:terminal/apps/Terminal.xapp \
		freebsd-x:TextEditor:60ac4b0d5ecf:texteditor/apps/TextEditor.xapp \
		freebsd-x:VideoPlayer:3a5d92568382:videoplayer/apps/VideoPlayer.xapp \
		freebsd-x:Weather:37d749a396c4:weather/apps/Weather.xapp \
		freebsd-x:tools:c4b122772ff0:tools/tools \
		freebsd-x:scripts:3b337e66ebb6:scripts/scripts \
		freebsd-x:build:c2d0550017fc:build/build
# END GH_TUPLE

post-extract:
	${LN} -sf build/meson.build ${WRKSRC}/meson.build
	${LN} -sf build/meson.options ${WRKSRC}/meson.options

post-install:
	# The boot services; freebsdx's own rc.d still starts the old xserver.
.for svc in xsessiond xblued
	${INSTALL_SCRIPT} ${WRKSRC}/core/xserver/rc.d/${svc} \
		${STAGEDIR}${PREFIX}/etc/rc.d/${svc}
.endfor
	@${MKDIR} ${STAGEDIR}/var/db/xblued
	# Test tools, not part of the desktop.
	${RM} ${STAGEDIR}${PREFIX}/bin/freebsdx-*-smoke

.include <bsd.port.mk>
