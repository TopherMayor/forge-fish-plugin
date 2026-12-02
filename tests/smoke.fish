# Smoke test: load the Forge fish integration in a clean interactive fish and
# check that its functions, key bindings and completions register without error.
#
# Run from the repository root with an isolated HOME/XDG config:
#
#   fish --no-config --interactive tests/smoke.fish </dev/null
#
# conf.d/forge.fish only loads in interactive shells, hence --interactive.
# A stub `forge` in tests/bin stands in for the real CLI.

set -g __smoke_failures 0

function __smoke_fail
    printf 'FAIL: %s\n' $argv >&2
    set -g __smoke_failures (math $__smoke_failures + 1)
end

function __smoke_pass
    printf 'ok: %s\n' $argv
end

# Fails when $argv[2] (an error log file) has any content.
function __smoke_expect_no_stderr --argument-names label errfile
    if test -s "$errfile"
        __smoke_fail "$label wrote to stderr:"
        sed 's/^/    /' "$errfile" >&2
    else
        __smoke_pass "$label produced no errors"
    end
end

if not status is-interactive
    __smoke_fail 'fish must run with --interactive so conf.d/forge.fish loads'
    exit 1
end

set -l repo_root (path resolve (path dirname (status filename))/..)
set -l conf_file "$repo_root/.config/fish/conf.d/forge.fish"
set -l comp_file "$repo_root/.config/fish/completions/forge.fish"
set -l tmp (mktemp -d)

set -gx PATH "$repo_root/tests/bin" $PATH
if test (command -s forge) != "$repo_root/tests/bin/forge"
    __smoke_fail 'stub forge is not first on PATH'
end

printf '# fish %s\n' $version

# 1. Source the plugin and its completions.
source "$conf_file" 2>"$tmp/conf.err"
set -l conf_status $status
__smoke_expect_no_stderr 'sourcing conf.d/forge.fish' "$tmp/conf.err"
test $conf_status -eq 0; or __smoke_fail "sourcing conf.d/forge.fish returned $conf_status"

source "$comp_file" 2>"$tmp/comp.err"
set -l comp_status $status
__smoke_expect_no_stderr 'sourcing completions/forge.fish' "$tmp/comp.err"
test $comp_status -eq 0; or __smoke_fail "sourcing completions/forge.fish returned $comp_status"

# 2. Load marker and defaults.
if set -q _FORGE_PLUGIN_LOADED
    __smoke_pass '_FORGE_PLUGIN_LOADED is set'
else
    __smoke_fail '_FORGE_PLUGIN_LOADED is not set'
end
test "$_FORGE_BIN" = forge; and __smoke_pass '_FORGE_BIN defaults to forge'; or __smoke_fail "_FORGE_BIN is '$_FORGE_BIN'"

# 3. Functions the plugin defines.
for fn in __forge_accept_line __forge_tab_complete __forge_paste_and_format \
        __forge_fzf __forge_short_id __forge_command_available fish_user_key_bindings \
        __forge_complete_provider_targets __forge_complete_provider_commands \
        __forge_complete_root_commands __forge_complete_prompt_commands \
        __forge_complete_conversation_commands __forge_complete_mcp_commands \
        __forge_complete_cmd_commands __forge_complete_vscode_commands \
        __forge_complete_workspace_commands __forge_complete_zsh_commands
    if functions -q $fn
        __smoke_pass "function $fn is defined"
    else
        __smoke_fail "function $fn is not defined"
    end
end

# 4. Key bindings.
for key in enter ctrl-j tab ctrl-v
    set -l binding (bind $key 2>/dev/null)
    if string match -q -- '*__forge_*' "$binding"
        __smoke_pass "key $key is bound to a forge function"
    else
        __smoke_fail "key $key is not bound to a forge function (got: $binding)"
    end
end

# 5. Completions resolve through the stub CLI.
# Completion helpers run inside `complete -C`, whose stderr is not the caller's,
# so call each helper directly to catch runtime errors in it.
for fn in (functions --all | string match '__forge_complete_*')
    set -l errfile (mktemp)
    $fn >/dev/null 2>$errfile
    __smoke_expect_no_stderr "running $fn" $errfile
    command rm -f $errfile
end

if test "$(__forge_complete_provider_targets | string match 'smoke-one*')" = (printf 'smoke-one\tSmokeOne (api.example.test) [yes]')
    __smoke_pass 'provider targets parse id, name, host and login state'
else
    __smoke_fail "provider targets parsed wrongly: $(__forge_complete_provider_targets)"
end

function __smoke_expect_completion --argument-names cmdline expected
    set -l errfile (mktemp)
    set -l candidates (complete -C "$cmdline" 2>$errfile | string replace -r '\t.*' '')
    __smoke_expect_no_stderr "completing '$cmdline'" $errfile
    command rm -f $errfile
    if contains -- $expected $candidates
        __smoke_pass "completing '$cmdline' offers $expected"
    else
        __smoke_fail "completing '$cmdline' did not offer $expected (got: $candidates)"
    end
end

__smoke_expect_completion 'forge ' info
__smoke_expect_completion 'forge ' provider
__smoke_expect_completion 'forge provider ' login
__smoke_expect_completion 'forge provider login ' smoke-one
__smoke_expect_completion 'forge conversation ' resume
__smoke_expect_completion 'forge zsh ' plugin
__smoke_expect_completion 'forge workspace ' sync

command rm -rf "$tmp"

if test $__smoke_failures -gt 0
    printf '\n%d smoke check(s) failed\n' $__smoke_failures >&2
    exit 1
end
printf '\nall smoke checks passed\n'
