#!/bin/bash
# TTY gruvbox palette: install the gruvbox dark-hard 16-color map into the
# Linux virtual consoles so a server machine sitting on the bare console
# (tty1, TERM=linux) approximates the same theme tmux.conf renders.
#
# The console cannot display the hex colors tmux.conf uses: the kernel VT
# has exactly 16 palette slots, and tmux/oh-my-posh hex values are mapped
# onto whatever palette the VT currently holds — the stock kernel palette,
# which looks nothing like gruvbox. setvtrgb overwrites the palette with
# gruvbox's own 16 colors, so the mapped approximations land on the
# intended hues (bg, accents, and the bright primaries tmux.conf leans on).
# Desktop machines are unaffected visually: X/Wayland ignore the VT palette.
#
# setvtrgb FILE format (kbd): three lines — red, green, blue — each with 16
# comma-separated decimal values, one per color index 0..15.
#
# Persistence: a small oneshot systemd unit re-applies the palette at boot
# after systemd-vconsole-setup, so console-setup/font changes cannot leave
# the consoles on the stock palette.
#
# Rollback: systemctl disable --now console-gruvbox.service, remove
# /etc/systemd/system/console-gruvbox.service and /etc/vtrgb-gruvbox.

[[ "$OSTYPE" == linux-gnu* ]] || exit 0

# System paths; tests override these so the whole run stays in a sandbox.
palette_file="${VTRGB_PALETTE_FILE:-/etc/vtrgb-gruvbox}"
unit_file="${VTRGB_UNIT_FILE:-/etc/systemd/system/console-gruvbox.service}"
unit_name="$(basename "$unit_file")"

if ! command -v setvtrgb >/dev/null 2>&1; then
    echo 'SKIP: setvtrgb not installed (kbd)' >&2
    exit 0
fi
if [[ -z "${TEMP_DIR:-}" ]]; then
    echo 'ERROR: TEMP_DIR is not set; run via an orchestrator' >&2
    exit 1
fi

setvtrgb_bin="$(command -v setvtrgb)"

# Gruvbox dark (hard-bg aligned with the tmux.conf theme): indices 0..15 are
# bg0_h, red, green, yellow, blue, purple, aqua, fg4, gray, and the eight
# bright variants — matching the community gruvbox dark palette.
palette_rows=(
    '29,204,152,215,69,177,104,168,146,251,184,250,131,211,142,235'
    '32,36,151,153,133,98,157,153,131,73,187,189,165,134,192,219'
    '33,29,26,33,136,134,106,132,116,52,38,47,152,155,124,178'
)

build_dir="$(mktemp -d "$TEMP_DIR/tty-palette.XXXXXX")"
printf '%s\n' "${palette_rows[@]}" >"$build_dir/vtrgb-gruvbox"
printf '%s\n' \
    '[Unit]' \
    'Description=Gruvbox palette for virtual terminals' \
    'After=systemd-vconsole-setup.service' \
    "ConditionPathExists=$setvtrgb_bin" \
    '' \
    '[Service]' \
    'Type=oneshot' \
    "ExecStart=$setvtrgb_bin $palette_file" \
    '' \
    '[Install]' \
    'WantedBy=multi-user.target' \
    >"$build_dir/console-gruvbox.service"

# The unit file embeds the palette path; rewrite both files on every run so
# path overrides and content updates always land.
sudo install -d -m 755 "$(dirname "$palette_file")" "$(dirname "$unit_file")" ||
    echo 'WARN: could not create the palette directories' >&2
if ! sudo install -m 644 "$build_dir/vtrgb-gruvbox" "$palette_file"; then
    echo 'WARNING: could not install the gruvbox palette' >&2
    exit 1
fi
if ! sudo install -m 644 "$build_dir/console-gruvbox.service" "$unit_file"; then
    echo 'WARNING: could not install the palette unit' >&2
    exit 1
fi

# Enable the boot-time re-apply; enable is idempotent, so always run it.
if ! sudo systemctl enable "$unit_name" >/dev/null 2>&1; then
    echo 'WARN: could not enable the palette unit' >&2
fi
sudo systemctl daemon-reload >/dev/null 2>&1 ||
    echo 'WARN: systemctl daemon-reload failed' >&2

# Apply immediately so the change does not wait for the next boot.
sudo "$setvtrgb_bin" "$palette_file" ||
    echo 'WARN: setvtrgb apply failed' >&2

rm -rf "$build_dir"
