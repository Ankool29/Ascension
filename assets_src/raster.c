// Carte de hauteur tirée du maillage : pour chaque texel, la roche la plus avancée (z max) sous lui.
// raster tris.bin x0 y0 step w h out.bin
#include <stdio.h>
#include <stdlib.h>
#include <math.h>
int main(int c, char **v) {
	FILE *f = fopen(v[1], "rb");
	fseek(f, 0, SEEK_END); long n = ftell(f) / 36; fseek(f, 0, SEEK_SET);
	float *t = malloc(n * 36); fread(t, 36, n, f); fclose(f);
	float x0 = atof(v[2]), y0 = atof(v[3]), st = atof(v[4]);
	int w = atoi(v[5]), h = atoi(v[6]);
	float *m = malloc(sizeof(float) * w * h);
	for (long i = 0; i < (long)w * h; i++) m[i] = -1e9f;
	for (long k = 0; k < n; k++) {
		float *p = t + k * 9;
		float ax = p[0], ay = p[1], az = p[2], bx = p[3], by = p[4], bz = p[5], cx = p[6], cy = p[7], cz = p[8];
		float d = (by - cy) * (ax - cx) + (cx - bx) * (ay - cy);
		if (fabsf(d) < 1e-9f) continue;
		int i0 = (int)ceilf((fminf(ax, fminf(bx, cx)) - x0) / st), i1 = (int)floorf((fmaxf(ax, fmaxf(bx, cx)) - x0) / st);
		int j0 = (int)ceilf((fminf(ay, fminf(by, cy)) - y0) / st), j1 = (int)floorf((fmaxf(ay, fmaxf(by, cy)) - y0) / st);
		if (i0 < 0) i0 = 0; if (j0 < 0) j0 = 0; if (i1 >= w) i1 = w - 1; if (j1 >= h) j1 = h - 1;
		for (int j = j0; j <= j1; j++) for (int i = i0; i <= i1; i++) {
			float x = x0 + i * st, y = y0 + j * st;
			float l1 = ((by - cy) * (x - cx) + (cx - bx) * (y - cy)) / d;
			float l2 = ((cy - ay) * (x - cx) + (ax - cx) * (y - cy)) / d;
			float l3 = 1 - l1 - l2;
			if (l1 < -1e-5f || l2 < -1e-5f || l3 < -1e-5f) continue;
			float z = l1 * az + l2 * bz + l3 * cz;
			if (z > m[j * w + i]) m[j * w + i] = z;
		}
	}
	f = fopen(v[7], "wb"); fwrite(m, sizeof(float), (long)w * h, f); fclose(f);
	return 0;
}
