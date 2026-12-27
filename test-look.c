/* For test-installer.sh: where on a disk some words are, "offset:word" a line. grep takes hours to say it. */
#include <err.h>
#include <fcntl.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>
int main(int argc, char **argv) {
	enum { N = 4 << 20, KEEP = 64 };
	if (argc < 3) errx(2, "usage: look disk word...");
	const int fd = open(argv[1], O_RDONLY);
	if (fd < 0) err(2, "%s", argv[1]);
	char *b = malloc(KEEP + N);
	if (!b) err(2, "memory");
	size_t kept = 0;
	long long at = 0;	/* of b[0] */
	ssize_t n;
	while ((n = read(fd, b + kept, N)) > 0) {
		const size_t have = kept + n;
		for (int i = 2; i < argc; ++i) {
			const size_t len = strlen(argv[i]);
			for (char *p = b; (p = memmem(p, b + have - p, argv[i], len)); ++p)
				if (p + len > b + kept) printf("%lld:%s\n", at + (p - b), argv[i]);
		}
		const size_t keep = have < KEEP ? have : KEEP;
		memmove(b, b + have - keep, keep);
		at += have - keep;
		kept = keep;
	}
	if (n < 0) err(2, "reading at %lld", at);
	fprintf(stderr, "looked through %lld bytes\n", at + (long long)kept);
	return 0;
}
