# cai — terminal Q&A through the locked-down claudechat daemon (bol LLM gateway).
# Talks directly to the daemon FIFO + out file; no external claudechat binary.
#
# The daemon is a single warm, stateful process. cai treats it as stateless:
# every turn is prefixed with /clear + /model, so messages never leak into each
# other. Conversation history is kept client-side in $_ai_history and replayed
# as text when --chat is used.

# Completions (kept here alongside the function rather than in completions/).
complete -c cai -s m -l model -xa "haiku sonnet opus" -d "Model to use"
complete -c cai -s s -l system -xa "(ls $__fish_config_dir/prompts/ 2>/dev/null)" -d "System prompt file"
complete -c cai -s c -l chat -d "Continue the previous conversation"
complete -c cai -s n -l nochat -d "Send without recording to history"
complete -c cai -s p -l print-history -d "Print conversation history and exit"
complete -c cai -s h -l history -xa "(complete -C'kitty @ get-text --extent=' | sed 's/--extent=//')" -d "Include recent terminal output"
complete -c cai -s H -l allhistory -d "Include all terminal history as context"
complete -c cai -l last-chat -d "Swap current and previous conversation"
complete -c cai -s d -l debug -d "Show the message sent to the daemon"

function ai --description "Send a prompt to Claude via the claudechat daemon"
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
        echo "cai: --model must be one of: haiku sonnet opus" >&2
        return 1
    end

    # assemble prompt: args + piped stdin + optional kitty terminal context
    set -l prompt (string join " " $argv)
    if not isatty stdin
        set -l piped (cat | string collect)
        test -n "$piped"; and set prompt (printf '%s\n\nContext from piped input:\n\n%s' "$prompt" "$piped")
    end
    set -q _flag_allhistory; and set _flag_history all
    if set -q _flag_history
        test -n "$_flag_history"; or set _flag_history last_non_empty_output
        set -l term (kitty @ get-text --extent=$_flag_history 2>/dev/null)
        test -n "$term"; and set prompt (printf '%s\n\nRecent terminal output:\n%s' "$prompt" "$term")
    end

    if test -z "$prompt"
        echo "Usage: cai [-m haiku|sonnet|opus] [-s SYSTEM] [-c] [-n] [-h|-H] [-p] <prompt>" >&2
        return 1
    end

    # ensure the daemon is warm (idempotent; only spawns when down)
    set -l D /tmp/claudechat
    set -q CLAUDECHAT_STATE; and set D $CLAUDECHAT_STATE
    set -l pid (cat $D/claude.pid 2>/dev/null)
    if test -z "$pid"; or not kill -0 $pid 2>/dev/null
        echo "cai: starting claudechat daemon…" >&2
        claudechat-spawn >&2; or begin
            echo "cai: daemon failed to start" >&2
            return 1
        end
    end

    # build the message: replay transcript for --chat; optional system preamble
    set -l msg "$prompt"
    if set -q _flag_chat; and test -n "$_ai_history"
        set msg (printf 'Continue this conversation.\n\n%s\n\nUser: %s' (_ai_transcript) "$prompt")
    end
    if set -q _flag_system
        set -l sysfile $__fish_config_dir/prompts/$_flag_system
        test -f "$sysfile"; and set msg (printf 'System instructions: %s\n\n%s' (cat "$sysfile") "$msg")
    end

    set -q _flag_debug; and printf 'cai: [model=%s] sending:\n%s\n---\n' "$_flag_model" "$msg" >&2

    # stateless turn: wipe context, set model, then send
    _ai_daemon_cmd $D "/clear"
    _ai_daemon_cmd $D "/model $_flag_model"
    set -l response (_ai_daemon_send $D "$msg")
    if test -z "$response"
        echo "cai: no reply from daemon" >&2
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

# Send a slash command to the daemon and discard the reply.
function _ai_daemon_cmd --argument-names D msg
    set -l pos (wc -c < $D/out | string trim)
    printf '%s\n' (printf '%s' $msg | jq -Rsc '{"type":"user","message":{"role":"user","content":.}}') > $D/in
    set -l deadline (math (date +%s) + 30)
    while test (date +%s) -lt $deadline
        tail -c +$(math $pos + 1) $D/out 2>/dev/null | grep -q '"type":"result"'; and return 0
        sleep 0.2
    end
    return 1  # timeout on slash cmd is non-fatal
end

# Send a user message to the daemon and print the assistant text reply.
function _ai_daemon_send --argument-names D msg
    set -l pos (wc -c < $D/out | string trim)
    printf '%s\n' (printf '%s' $msg | jq -Rsc '{"type":"user","message":{"role":"user","content":.}}') > $D/in
    set -l timeout 300
    set -q CLAUDECHAT_TIMEOUT; and set timeout $CLAUDECHAT_TIMEOUT
    set -l deadline (math (date +%s) + $timeout)
    while test (date +%s) -lt $deadline
        if tail -c +$(math $pos + 1) $D/out 2>/dev/null | grep -q '"type":"result"'
            tail -c +$(math $pos + 1) $D/out \
                | jq -rn '[inputs | try (select(.type == "assistant") | .message.content[] | select(.type == "text") | .text)] | join("")' \
                | string trim
            return 0
        end
        sleep 0.2
    end
    echo "cai: timed out waiting for reply" >&2
    return 1
end

function _ai_transcript --description "Render \$_ai_history as a plain-text transcript"
    test -n "$_ai_history"; or return
    echo "[$_ai_history]" | jq -r '.[] | (if .role == "user" then "User: " else "Assistant: " end) + .content'
end

function _ai_print_history --description "Pretty-print the current cai conversation"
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
