# shellcheck shell=bash
# Sourced by the modules that install per-user systemd units.
# The Easyset session keeps its settings in ~/.easyset/config, but it sets XDG_CONFIG_HOME only after
# systemd --user has started. So systemd still reads units from ~/.config, and what it starts does not
# know about the profile unless the unit says so.
ES_PROFILE_CONFIG="$HOME/.easyset/config"

# the folder systemd --user reads
es_unit_dir() {
    local config="${XDG_CONFIG_HOME:-$HOME/.config}"
    [ "$config" != "$ES_PROFILE_CONFIG" ] || config="$HOME/.config"
    echo "$config/systemd/user"
}

# [Unit] line: units of the Easyset profile stay idle in the plain Xfce session
es_unit_condition() {
    [ "${XDG_CONFIG_HOME:-}" != "$ES_PROFILE_CONFIG" ] || echo "ConditionEnvironment=EASYSET_SESSION=1"
}

# [Service] lines: the settings folders of the session that installs the unit
es_unit_env() {
    local v
    for v in XDG_CONFIG_HOME XDG_CACHE_HOME XDG_STATE_HOME; do
        [ -z "${!v:-}" ] || echo "Environment=\"$v=${!v}\""
    done
}
