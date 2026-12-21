# List targets
default:
    just --list

# Apply packages based on current lockfile
apply:
    @just list-outdated | jq -R . | paste -sd, - | { read -r x; NVIM= nvim --headless "+lua vim.pack.update({$x},{force=true,target='lockfile'})" +qa; }

# Delete packages that are no longer active
delete:
    @just list-deleted | while read -r p; do NVIM= nvim --headless "+lua=vim.pack.del({\"$p\"})" +qa; echo; done

# Link to default nvim config location
init:
    ln -sfn "$PWD" "$HOME/.config/nvim"

# List packages that have been updated but not yet applied
list-outdated:
    @{ echo 'return '; NVIM= nvim --headless "+lua=vim.pack.get(nil,{offline=false})" +qa 2>&1;} | yq -p lua 'map(select(.active) | "\(.spec.name)\t\(.rev)\t\(.rev_to)")[]' | while read -r n r rt; do [ $r = $rt ] || echo $n; done

# List packages that are no longer active and should be deleted
list-deleted:
    @{ echo 'return '; NVIM= nvim --headless "+lua=vim.pack.get(nil,{offline=false})" +qa 2>&1;} | yq -p lua 'map(select(.active != true) | .spec.name)[]'

# Load config in a clean env; fail on errors, deprecations and :checkhealth errors
smoke:
    #!/usr/bin/env bash
    x=$(mktemp -d); mkdir -p $x/config $x/data/nvim/site; ln -s "$PWD" $x/config/nvim # site must exist at startup to be on rtp
    XDG_CONFIG_HOME=$x/config XDG_DATA_HOME=$x/data XDG_STATE_HOME=$x/state XDG_CACHE_HOME=$x/cache NVIM= \
        nvim --headless --cmd "luafile .github/scripts/smoke.lua"

# Test renovate
test-renovate:
    LOG_LEVEL=debug , renovate --token $(gh auth token) --dry-run=full mikaelelkiaer/nvim-config
    # LOG_LEVEL=debug , renovate --token "$(gh auth token)" --platform local
