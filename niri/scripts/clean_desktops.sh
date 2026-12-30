#!/usr/bin/env bash
set -euo pipefail

STATE="$HOME/.cache/niri-clean-desktops-state"
FOCUSED_STATE="${STATE}.focused"
mkdir -p "$HOME/.cache"

workspaces=$(niri msg --json workspaces)
windows=$(niri msg --json windows)

# Проверяем, есть ли окна на активных workspace
has_windows=$(jq -rn \
    --argjson ws "$workspaces" \
    --argjson wins "$windows" '
    ($wins | map(.workspace_id)) as $used |
    any($ws[];
        .is_active == true
        and (.id as $id | $used | index($id) != null)
    )
')

# Если все активные workspace пусты — восстанавливаем прежние
if [[ "$has_windows" == "false" ]]; then
    if [[ ! -f "$STATE" ]]; then
        exit 0
    fi

    while IFS=$'\t' read -r output id; do
        [[ -n "$output" && -n "$id" ]] || continue

        # По сохранённому ID находим актуальный индекс
        idx=$(jq -r --arg output "$output" --argjson id "$id" '
            [.[] | select(.id == $id and .output == $output)]
            | if length > 0 then .[0].idx else empty end
        ' <<< "$workspaces")

        [[ -n "$idx" ]] || continue

        niri msg action focus-monitor "$output"
        niri msg action focus-workspace "$idx"
    done < "$STATE"

    focused=$(cat "$FOCUSED_STATE" 2>/dev/null || true)
    if [[ -n "$focused" ]]; then
        niri msg action focus-monitor "$focused"
    fi

    rm -f "$STATE" "$FOCUSED_STATE"
    exit 0
fi



# Каждый раз сохраняем актуальные workspace перед сворачиванием.
jq -r '
    .[]
    | select(.is_active == true and .output != null)
    | [.output, .id] | @tsv
' <<< "$workspaces" > "$STATE"

jq -r '
    [.[] | select(.is_focused == true) | .output][0] // empty
' <<< "$workspaces" > "$FOCUSED_STATE"


# Находим пустой workspace для каждого монитора.
# Для переключения используем IDX, а не ID.
targets=$(jq -rn \
    --argjson ws "$workspaces" \
    --argjson wins "$windows" '
    ($wins | map(.workspace_id)) as $used |
    [$ws[]
      | select(
          .output != null
          and ((.id as $id | $used | index($id)) == null)
        )
    ]
    | group_by(.output)[]
    | max_by(.idx)
    | [.output, .idx] | @tsv
')

if [[ -z "$targets" ]]; then
    echo "Не найдены пустые workspace."
    exit 1
fi

while IFS=$'\t' read -r output idx; do
    [[ -n "$output" && -n "$idx" ]] || continue
    niri msg action focus-monitor "$output"
    niri msg action focus-workspace "$idx"
done <<< "$targets"

# Возвращаем фокус на исходный монитор
focused=$(cat "$FOCUSED_STATE" 2>/dev/null || true)
if [[ -n "$focused" ]]; then
    niri msg action focus-monitor "$focused"
fi

