PORTNAME=	freebsd-x-kmod
# The kernel it is built for comes first: a kernel upgrade needs a rebuild,
# and the version shows it. update.sh sets the commits and the later one's date.
XDRM_DATE=	202612260422
PORTVERSION=	0.1.${OSVERSION}.${XDRM_DATE}
DISTVERSION=	0.1.${XDRM_DATE}
CATEGORIES=	graphics

MAINTAINER=	freebsd-x@users.noreply.github.com
COMMENT=	FreeBSD-X's kernel modules: xdrm (displays) and xtfs (sticks)
WWW=		https://github.com/freebsd-x/xdrm

LICENSE=	BSD2CLAUSE MIT
LICENSE_COMB=	multi
# (Each with what it has from others: the post-extract below puts them together.)
LICENSE_FILE_BSD2CLAUSE=	${WRKDIR}/LICENSE.xdrm
LICENSE_FILE_MIT=	${WRKDIR}/LICENSE.xtfs

ONLY_FOR_ARCHS=	amd64
ONLY_FOR_ARCHS_REASON=	only developed and tested on amd64

USES=		kmod uidfix
USE_GITHUB=	yes
GH_ACCOUNT=	freebsd-x
GH_PROJECT=	xdrm
GH_TAGNAME=	2a07725c03ce

# xtfs, the file system for sticks, from its own repository (update.sh sets the commit).
GH_TUPLE=	freebsd-x:xtfs:cd0ed45e16ed:xtfs

MODULES=	xdrm xdrm_fb xdrm_intel xdrm_radeon
PLIST_FILES=	${MODULES:S,^,${KMODDIR}/,:S,$,.ko,} ${KMODDIR}/xtfs.ko

post-extract:
	${CAT} ${WRKSRC}/LICENSE ${WRKSRC}/LICENSE.third-party > ${WRKDIR}/LICENSE.xdrm
	${CAT} ${WRKSRC_xtfs}/LICENSE ${WRKSRC_xtfs}/LICENSE.third-party > ${WRKDIR}/LICENSE.xtfs

post-build:
	${SETENV} ${MAKE_ENV} ${MAKE_CMD} -C ${WRKSRC_xtfs}/kernel

do-install:
	${MKDIR} ${STAGEDIR}${KMODDIR}
.for m in ${MODULES}
	${INSTALL_KLD} ${WRKSRC}/modules/${m}/${m}.ko ${STAGEDIR}${KMODDIR}
.endfor
	${INSTALL_KLD} ${WRKSRC_xtfs}/kernel/xtfs.ko ${STAGEDIR}${KMODDIR}

.include <bsd.port.mk>
