PORTNAME=	freebsd-x-shares
# Set, with GH_TUPLE, by packaging/ports/update.sh.
DISTVERSION=	1.0.0.202612270000
CATEGORIES=	net

MAINTAINER=	freebsd-x@users.noreply.github.com
COMMENT=	Other computers' shared folders in FreeBSD-X's Files
WWW=		https://github.com/freebsd-x/xserver

# Its own source is MIT; linked with Samba's libsmbclient, the program is GPLv3.
LICENSE=	GPLv3

ONLY_FOR_ARCHS=	amd64
ONLY_FOR_ARCHS_REASON=	the desktop it belongs to is only developed and tested on amd64

LIB_DEPENDS=	libsmbclient.so.0:net/samba424
RUN_DEPENDS=	freebsd-x>0:x11-wm/freebsd-x

USES=		compiler:c++20-lang pkgconfig
USE_GITHUB=	nodefault
GH_TUPLE=	freebsd-x:protocol:000000000000:protocol/include \
		freebsd-x:xserver:000000000000:xserver/core/xserver \
		freebsd-x:build:000000000000:build/build

SOURCE_MIT=	${WRKSRC}/core/xserver/LICENSE
PLIST_FILES=	bin/xsmb
PORTDOCS=	LICENSE.MIT
OPTIONS_DEFINE=	DOCS

# One file, built as the platform's meson.build does it.
do-build:
	cd ${WRKSRC} && ${CXX} ${CXXFLAGS} -std=c++23 -D_FILE_OFFSET_BITS=64 \
		-Iinclude -Icore/xserver/include $$(pkg-config --cflags smbclient) \
		-o xsmb core/xserver/daemons/xsmb/xsmb.cc \
		${LDFLAGS} $$(pkg-config --libs smbclient) -Wl,-rpath,${LOCALBASE}/lib/samba4

do-install:
	${INSTALL_PROGRAM} ${WRKSRC}/xsmb ${STAGEDIR}${PREFIX}/bin

do-install-DOCS-on:
	${MKDIR} ${STAGEDIR}${DOCSDIR}
	${INSTALL_DATA} ${SOURCE_MIT} ${STAGEDIR}${DOCSDIR}/LICENSE.MIT

.include <bsd.port.mk>
