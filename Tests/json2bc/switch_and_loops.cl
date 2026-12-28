int twice(int n);

struct Pair {
    int a;
    int b;
};

int twice(int n) {
    return n * 2;
}

int main() {
    int hits = 0;
    int row[4];
    for (int i = 0; i < 6; i++) {
        switch (i) {
            case 0:
                hits += 1;
            case 1:
                hits += 10;
                break;
            case 3:
                continue;
            default:
                hits += 100;
        }
        hits += twice(1);
    }
    for (int i = 3; i >= 0; i--) row[i] = i * i;
    struct Pair p;
    p.a = row[2];
    p.b = row[3];
    int zero = 0;
    if (zero != 0 && 10 / zero > 1) printf("no\n");
    printf("%d %d %d %s\n", hits, p.a, p.b, hits > 5 || 1 / zero ? "yes" : "no");
    return 0;
}
