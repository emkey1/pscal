# Four links, a line each, from the top of the screen.
printf '\033[H\033[2J'
for address in https://example.com/page mailto:someone@example.com file:///etc/hosts x-other-app://do; do
    printf '\033]8;;%s\033\\a link to click\033]8;;\033\\\n' "$address"
done
