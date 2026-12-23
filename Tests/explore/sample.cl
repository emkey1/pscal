struct Point { int x; int y; };

/* The square of n, or 0 when it is odd. */
int evenSquare(int n) {
    if (n % 2 == 0) {
        return n * n;
    }
    return 0;
}

int main() {
    int total = 0;
    int squares[5];
    struct Point p;
    for (int i = 0; i < 5; i++) {
        squares[i] = evenSquare(i + 1);
        total += squares[i];
    }
    p.x = 2 + 3 * 4;
    p.y = total;
    printf("Total: %d é\n", total);
    printf("%d %d\n", p.x, p.y);
    return 0;
}
