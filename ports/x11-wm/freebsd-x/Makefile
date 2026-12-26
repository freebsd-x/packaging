PORTNAME=	freebsd-x
# Set, with GH_TUPLE, by packaging/ports/update.sh: the project version and
# the date of the newest commit pinned, so each snapshot is an upgrade.
DISTVERSION=	1.0.0.202612260533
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
GH_TUPLE=	freebsd-x:protocol:74b7f4f99c35:protocol/include \
		freebsd-x:xserver:276563a307d2:xserver/core/xserver \
		freebsd-x:wayland-bridge:665df92a09f2:wayland_bridge/core/wayland-bridge \
		freebsd-x:xkit:49929b727739:xkit/sdk/xkit \
		freebsd-x:xrender:33fe60fbd7c4:xrender/sdk/xrender \
		freebsd-x:xweb:93842086778b:xweb/sdk/xweb \
		freebsd-x:x3d:d3c323017096:x3d/sdk/x3d \
		freebsd-x:xshell:63cb1cb6aaa8:xshell/core/xshell \
		freebsd-x:xlogin:9356cfa81d6f:xlogin/core/xlogin \
		freebsd-x:lockscreen:e7693a1ab3b0:lockscreen/core/lockscreen \
		freebsd-x:xdrm:2a07725c03ce:xdrm/kernel/xdrm \
		freebsd-x:xtfs:cd0ed45e16ed:xtfs/kernel/xtfs \
		freebsd-x:AppManager:1b2119c54acf:appmanager/apps/AppManager.xapp \
		freebsd-x:Archive:8e8c05b6da66:archive/apps/Archive.xapp \
		freebsd-x:Assistant:739b541e9c34:assistant/apps/Assistant.xapp \
		freebsd-x:Browser:2cb52d27bb2f:browser/apps/Browser.xapp \
		freebsd-x:Calculator:f7add8d4d4e7:calculator/apps/Calculator.xapp \
		freebsd-x:Calendar:9324d336d18f:calendar/apps/Calendar.xapp \
		freebsd-x:Camera:5549b98a54f6:camera/apps/Camera.xapp \
		freebsd-x:Clock:61bfd2004d3b:clock/apps/Clock.xapp \
		freebsd-x:ColorPicker:ca6c1294ac39:colorpicker/apps/ColorPicker.xapp \
		freebsd-x:Contacts:17aaad8d4624:contacts/apps/Contacts.xapp \
		freebsd-x:DemoApp:b03a259b9514:demoapp/apps/DemoApp.xapp \
		freebsd-x:DiskManager:88324c7d9f3c:diskmanager/apps/DiskManager.xapp \
		freebsd-x:Files:79c693478eeb:files/apps/Files.xapp \
		freebsd-x:FontManager:cb0c1ea728f0:fontmanager/apps/FontManager.xapp \
		freebsd-x:GpuDemo:255262fdddc8:gpudemo/apps/GpuDemo.xapp \
		freebsd-x:ImageViewer:7e9b91a81f49:imageviewer/apps/ImageViewer.xapp \
		freebsd-x:Installer:fc34a9278c1c:installer/apps/Installer.xapp \
		freebsd-x:Mail:de0c9cfb2c63:mail/apps/Mail.xapp \
		freebsd-x:Maps:262aa913abd0:maps/apps/Maps.xapp \
		freebsd-x:MusicPlayer:888c085f6b9d:musicplayer/apps/MusicPlayer.xapp \
		freebsd-x:Notes:d6299da73189:notes/apps/Notes.xapp \
		freebsd-x:PDFViewer:d09f58b5d4a3:pdfviewer/apps/PDFViewer.xapp \
		freebsd-x:Recovery:a2255ffbae61:recovery/apps/Recovery.xapp \
		freebsd-x:Scene3D:a29dc515190e:scene3d/apps/Scene3D.xapp \
		freebsd-x:Settings:eea0af951905:settings/apps/Settings.xapp \
		freebsd-x:TaskManager:cb4efd94311a:taskmanager/apps/TaskManager.xapp \
		freebsd-x:Terminal:aa082dee8133:terminal/apps/Terminal.xapp \
		freebsd-x:TextEditor:7df8ad330242:texteditor/apps/TextEditor.xapp \
		freebsd-x:VideoPlayer:2e3f9d036fb3:videoplayer/apps/VideoPlayer.xapp \
		freebsd-x:Weather:f0d1be3f3025:weather/apps/Weather.xapp \
		freebsd-x:Welcome:9788c0a7969a:welcome/apps/Welcome.xapp \
		freebsd-x:tools:8aaa9259b8e7:tools/tools \
		freebsd-x:scripts:c1c9dad5415d:scripts/scripts \
		freebsd-x:build:47a521979fb6:build/build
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

.include <bsd.port.mk>
