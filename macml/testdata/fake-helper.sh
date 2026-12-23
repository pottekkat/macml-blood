#!/bin/sh
# Stands in for macml-helper in the client tests: it speaks the same protocol, and each method
# shows one way a helper can behave. It counts on requests that end with their id.

result() { printf '{"jsonrpc":"2.0","id":%s,"result":%s}\n' "$1" "$2"; }
failure() { printf '{"jsonrpc":"2.0","id":%s,"error":%s}\n' "$1" "$2"; }

waiting=
while IFS= read -r line; do
    id=${line##*\"id\":}
    id=${id%%[,\}]*}
    method=${line#*\"method\":\"}
    method=${method%%\"*}
    params=${line#*\"params\":}
    params=${params%,\"id\":*}

    case $method in
    initialize) result "$id" '{"protocolVersion":1,"version":"fake","os":"test"}' ;;
    '$/cancelRequest')
        waiting="$waiting $id"
        failure "$id" '{"code":-32800,"message":"cancelled"}'
        ;;
    echo) result "$id" "$params" ;;
    pid) result "$id" $$ ;;
    # Never answers unless it is cancelled.
    wait) ;;
    # The ids of the requests that were cancelled.
    cancelled) result "$id" "\"$waiting\"" ;;
    invalid) failure "$id" '{"code":1000,"message":"bad input"}' ;;
    unavailable) failure "$id" '{"code":1001,"message":"not installed"}' ;;
    framework) failure "$id" '{"code":1002,"message":"it broke","data":{"domain":"com.apple.Vision","code":9}}' ;;
    crash)
        echo 'fatal error: boom' >&2
        exit 3
        ;;
    crash-loudly)
        i=0
        while [ $i -lt 2000 ]; do
            echo "line $i" >&2
            i=$((i + 1))
        done
        exit 1
        ;;
    # Answers and then exits.
    last-words)
        result "$id" '"bye"'
        exit 0
        ;;
    # Writes more to standard error than std keeps (std.sys.MAX_CAPTURE_BYTES) before it answers.
    chatter)
        dd if=/dev/zero bs=1000000 count=140 >&2 2>/dev/null
        result "$id" '"done"'
        ;;
    garbage) echo 'not json' ;;
    no-result) printf '{"jsonrpc":"2.0","id":%s}\n' "$id" ;;
    noise)
        printf '{"jsonrpc":"2.0","id":null,"result":1}\n'
        result 999999 2
        result "$id" 3
        ;;
    close-stdout)
        exec >&-
        sleep 30
        ;;
    # Keeps running after its input is closed.
    linger)
        result "$id" $$
        sleep 30
        ;;
    *) failure "$id" '{"code":-32601,"message":"unknown method"}' ;;
    esac
done
