PORTNAME=	freebsd-x
# Set, with GH_TUPLE, by packaging/ports/update.sh: the project version and
# the date of the newest commit pinned, so each snapshot is an upgrade.
DISTVERSION=	1.0.0.202612180848
CATEGORIES=	x11-wm wayland

MAINTAINER=	freebsd-x@users.noreply.github.com
COMMENT=	Desktop for FreeBSD: compositor, shell, toolkit and apps
WWW=		https://github.com/freebsd-x

LICENSE=	MIT OFL11
LICENSE_COMB=	multi
LICENSE_FILE_MIT=	${WRKSRC}/build/LICENSE

ONLY_FOR_ARCHS=	amd64
ONLY_FOR_ARCHS_REASON=	the compositor and xdrm are only developed and tested on amd64

BUILD_DEPENDS=	glslc:graphics/shaderc \
		vulkan-headers>0:graphics/vulkan-headers \
		wayland-protocols>=1.15:graphics/wayland-protocols \
		wayland-scanner:graphics/wayland
RUN_DEPENDS=	mesa-dri>0:graphics/mesa-dri \
		noto-basic>0:x11-fonts/noto-basic \
		noto-emoji>0:x11-fonts/noto-emoji \
		noto-sans-kr>0:x11-fonts/noto-sans-kr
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
		libwhisper.so:audio/whisper.cpp \
		libxkbcommon.so:x11/libxkbcommon

USES=		gl jpeg meson pkgconfig python:build ssl
USE_GL=		egl gbm glesv2
USE_LDCONFIG=	yes

# No unit tests in the package, and no automagic dependency on gtest; voice
# input (whisper.cpp) always, so every package's Assistant can listen.
MESON_ARGS=	-Dtests=disabled -Dvoice=enabled

# The platform is one meson build over many repos, laid out as the manifest
# (github.com/freebsd-x/manifest) lays them out; the root meson.build and
# meson.options come from the build repo, as repo's linkfile puts them.
USE_GITHUB=	nodefault
# BEGIN GH_TUPLE (update.sh)
GH_TUPLE=	freebsd-x:protocol:153395aa8a5d:protocol/include \
		freebsd-x:xserver:62391432bc92:xserver/core/xserver \
		freebsd-x:wayland-bridge:10a591a40f36:wayland_bridge/core/wayland-bridge \
		freebsd-x:xkit:f99145baeaee:xkit/sdk/xkit \
		freebsd-x:xrender:f763d87e2bce:xrender/sdk/xrender \
		freebsd-x:xweb:cd1594e6340d:xweb/sdk/xweb \
		freebsd-x:xshell:716597d07b9c:xshell/core/xshell \
		freebsd-x:xlogin:ce2e33bce06e:xlogin/core/xlogin \
		freebsd-x:lockscreen:58637dbfeb9e:lockscreen/core/lockscreen \
		freebsd-x:xdrm:f2c0c0eb9e02:xdrm/kernel/xdrm \
		freebsd-x:AppManager:c348ec1050fa:appmanager/apps/AppManager.xapp \
		freebsd-x:Archive:d1856588d743:archive/apps/Archive.xapp \
		freebsd-x:Assistant:669a9b5aee1e:assistant/apps/Assistant.xapp \
		freebsd-x:Browser:d2b191c47337:browser/apps/Browser.xapp \
		freebsd-x:Calculator:07a39aab8e48:calculator/apps/Calculator.xapp \
		freebsd-x:Calendar:2d5ee4692348:calendar/apps/Calendar.xapp \
		freebsd-x:Camera:4abcdcffcdfc:camera/apps/Camera.xapp \
		freebsd-x:Clock:6b9224c1fdd3:clock/apps/Clock.xapp \
		freebsd-x:ColorPicker:4c060b51d476:colorpicker/apps/ColorPicker.xapp \
		freebsd-x:Contacts:c0f10f40432c:contacts/apps/Contacts.xapp \
		freebsd-x:DemoApp:b03a259b9514:demoapp/apps/DemoApp.xapp \
		freebsd-x:DiskManager:5e49e2be9e44:diskmanager/apps/DiskManager.xapp \
		freebsd-x:Files:ea8cffb36502:files/apps/Files.xapp \
		freebsd-x:FontManager:d06a620e0f0d:fontmanager/apps/FontManager.xapp \
		freebsd-x:GpuDemo:255262fdddc8:gpudemo/apps/GpuDemo.xapp \
		freebsd-x:ImageViewer:3a6504684d19:imageviewer/apps/ImageViewer.xapp \
		freebsd-x:Mail:e5c5c023ef69:mail/apps/Mail.xapp \
		freebsd-x:Maps:a96aa6e24a92:maps/apps/Maps.xapp \
		freebsd-x:MusicPlayer:8eacc4a08aee:musicplayer/apps/MusicPlayer.xapp \
		freebsd-x:Notes:d9d00478088c:notes/apps/Notes.xapp \
		freebsd-x:PDFViewer:339e11d0540f:pdfviewer/apps/PDFViewer.xapp \
		freebsd-x:Settings:b6c6d78da768:settings/apps/Settings.xapp \
		freebsd-x:TaskManager:1dedb6267c6b:taskmanager/apps/TaskManager.xapp \
		freebsd-x:Terminal:ef89a0b9382f:terminal/apps/Terminal.xapp \
		freebsd-x:TextEditor:700de56dd9ec:texteditor/apps/TextEditor.xapp \
		freebsd-x:VideoPlayer:394a671c4350:videoplayer/apps/VideoPlayer.xapp \
		freebsd-x:Weather:d74867510664:weather/apps/Weather.xapp \
		freebsd-x:Welcome:7f929f95bf21:welcome/apps/Welcome.xapp \
		freebsd-x:tools:a8ab14996a88:tools/tools \
		freebsd-x:scripts:14f44d20c659:scripts/scripts \
		freebsd-x:build:f29f06db9f03:build/build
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
	# The system log: the desktop's events and xsessiond, in /var/log/freebsdx.log.
	@${MKDIR} ${STAGEDIR}${PREFIX}/etc/syslog.d ${STAGEDIR}${PREFIX}/etc/newsyslog.conf.d
	${INSTALL_DATA} ${WRKSRC}/core/xserver/syslog/freebsdx.conf \
		${STAGEDIR}${PREFIX}/etc/syslog.d/freebsdx.conf
	${INSTALL_DATA} ${WRKSRC}/core/xserver/syslog/newsyslog-freebsdx.conf \
		${STAGEDIR}${PREFIX}/etc/newsyslog.conf.d/freebsdx.conf
	# Test tools, not part of the desktop.
	${RM} ${STAGEDIR}${PREFIX}/bin/freebsdx-*-smoke

.include <bsd.port.mk>
