# ai — terminal Q&A through the claudechatd daemon (bol LLM gateway).
# Talks to the daemon's Unix socket; the daemon owns/monitors claude and returns
# clean text.
#
# The daemon is a single warm, stateful process. ai treats it as stateless:
# every turn is prefixed with /clear + /model, so messages never leak into each
# other. Conversation history is kept client-side in $_ai_history and replayed
# as text when --chat is used.

# Completions (kept here alongside the function rather than in completions/).
complete -c ai -s m -l model -xa "haiku sonnet opus" -d "Model to use"
complete -c ai -s s -l system -xa "(ls $__fish_config_dir/prompts/ 2>/dev/null)" -d "System prompt file"
complete -c ai -s c -l chat -d "Continue the previous conversation"
complete -c ai -s n -l nochat -d "Send without recording to history"
complete -c ai -s p -l print-history -d "Print conversation history and exit"
complete -c ai -s h -l history -xa "(complete -C'kitty @ get-text --extent=' | sed 's/--extent=//')" -d "Include recent terminal output"
complete -c ai -s H -l allhistory -d "Include all terminal history as context"
complete -c ai -l last-chat -d "Swap current and previous conversation"
complete -c ai -s d -l debug -d "Show the message sent to the daemon"

function ai --description "Send a prompt to Claude via the claudechatd daemon"
    argparse d/debug 'm/model=' 's/system=' c/chat n/nochat \
             'h/history=?' H/allhistory p/print-history last-chat -- $argv
    or return

    if set -q _flag_print_history
        _ai_print_history
        return
    end

    if set -q _flag_last_chat
        set -l tmp "$_ai_history"
        set -U _ai_history "$_ai_history_prev"
        set -U _ai_history_prev "$tmp"
        echo "Switched to previous conversation."
        return
    end

    set -q _flag_model; or set _flag_model sonnet
    if not contains -- $_flag_model haiku sonnet opus
        echo "ai: --model must be one of: haiku sonnet opus" >&2
        return 1
    end

    # assemble prompt: args + piped stdin + optional kitty terminal context
    set -l prompt (string join " " $argv)
    if not isatty stdin
        set piped_input; while read -l line; set -a piped_input $line; end
        set prompt (string join -- \n "$prompt\n" "Here is some context from piped input:\n\n" "$piped_input")
    end
    set -q _flag_allhistory; and set _flag_history all
    if set -q _flag_history
        test -n "$_flag_history"; or set _flag_history last_non_empty_output
        set -l term (kitty @ get-text --extent=$_flag_history 2>/dev/null)
        test -n "$term"; and set prompt (printf '%s\n\nRecent terminal output:\n%s' "$prompt" "$term")
    end

    if test -z "$prompt"
        echo "Usage: ai [-m haiku|sonnet|opus] [-s SYSTEM] [-c] [-n] [-h|-H] [-p] <prompt>" >&2
        return 1
    end

    # socket to the daemon; ensure it is up and warm (auto-start if needed)
    set -l sock ~/.local/state/claudechat/claudechatd.sock
    test -n "$CLAUDECHAT_STATE"; and set sock "$CLAUDECHAT_STATE/claudechatd.sock"
    _ai_ensure_daemon "$sock"; or return 1

    set -l timeout 300
    set -q CLAUDECHAT_TIMEOUT; and set timeout $CLAUDECHAT_TIMEOUT

    # build the message: replay transcript for --chat; optional system preamble
    set -l msg "$prompt"
    if set -q _flag_chat; and test -n "$_ai_history"
        set msg (printf 'Continue this conversation.\n\n%s\n\nUser: %s' (_ai_transcript) "$prompt")
    end
    if set -q _flag_system
        set -l sysfile $__fish_config_dir/prompts/$_flag_system
        test -f "$sysfile"; and set msg (printf 'System instructions: %s\n\n%s' (cat "$sysfile") "$msg")
    end

    set -q _flag_debug; and printf 'ai: [model=%s] sending:\n%s\n---\n' "$_flag_model" "$msg" >&2

    # resolve short aliases to full IDs so /model matches managed settings pins
    set -l model_id $_flag_model
    switch $_flag_model
        case haiku; set model_id claude-haiku-4-5-20251001
        case sonnet; set model_id claude-sonnet-4-6
        case opus;  set model_id claude-opus-4-8
    end

    # stateless turn: wipe context, set model, then send
    _ai_send "$sock" "/clear" 30 >/dev/null 2>&1
    _ai_send "$sock" "/model $model_id" 30 >/dev/null 2>&1
    set -l response (_ai_send "$sock" "$msg" $timeout)
    or return 1
    if test -z "$response"
        echo "ai: no reply from daemon" >&2
        return 1
    end

    # record history unless --nochat; default one-shot replaces (not appends to) history
    if not set -q _flag_nochat
        set -l uesc (printf '%s' "$prompt" | jq -Rs .)
        set -l aesc (printf '%s' "$response" | jq -Rs .)
        set -l exchange (printf '{"role":"user","content":%s},{"role":"assistant","content":%s}' "$uesc" "$aesc")
        if set -q _flag_chat
            set -U _ai_history (test -n "$_ai_history"; and printf '%s,%s' "$_ai_history" "$exchange"; or printf '%s' "$exchange")
        else
            set -U _ai_history_prev "$_ai_history"
            set -U _ai_history "$exchange"
        end
    end

    printf '%s\n' $response
end

# Ensure the daemon is up and warm; auto-start it if needed. A cheap /clear turn
# is the readiness probe (only succeeds once claude is warm). Starting a spare
# daemon is safe — claudechatd's single-instance guard makes duplicates self-exit.
function _ai_ensure_daemon --argument-names sock
    _ai_send "$sock" "/clear" 30 >/dev/null 2>&1; and return 0
    echo "ai: starting claudechatd…" >&2
    nohup claudechatd >/dev/null 2>&1 &
    disown
    for i in (seq 1 90)
        _ai_send "$sock" "/clear" 30 >/dev/null 2>&1; and return 0
        sleep 1
    end
    echo "ai: daemon not ready" >&2
    return 1
end

# One request/reply over the socket: send {"prompt","timeout"}, print .text.
# Prints the daemon's error to stderr and returns 1 on failure.
function _ai_send --argument-names sock msg timeout
    test -n "$timeout"; or set timeout 300
    if not test -S "$sock"
        echo "ai: daemon not running" >&2
        return 1
    end
    set -l resp (printf '%s' "$msg" | jq -Rsc "{prompt: ., timeout: $timeout}" | nc -U "$sock" 2>/dev/null)
    if test -z "$resp"
        echo "ai: no reply from daemon" >&2
        return 1
    end
    set -l err (printf '%s' "$resp" | jq -r '.error // empty' 2>/dev/null)
    if test -n "$err"
        echo "ai: $err" >&2
        return 1
    end
    printf '%s' "$resp" | jq -r '.text'
end

function _ai_transcript --description "Render \$_ai_history as a plain-text transcript"
    test -n "$_ai_history"; or return
    echo "[$_ai_history]" | jq -r '.[] | (if .role == "user" then "User: " else "Assistant: " end) + .content'
end

function _ai_print_history --description "Pretty-print the current ai conversation"
    if test -z "$_ai_history"
        echo "No conversation history."
        return
    end
    echo "[$_ai_history]" | jq -c '.[]' | while read -l entry
        if test (echo $entry | jq -r '.role') = user
            set_color green; echo -n "❯ "
        else
            set_color blue
        end
        printf '%s\n' (echo $entry | jq -r '.content')
        set_color normal
    end
end
