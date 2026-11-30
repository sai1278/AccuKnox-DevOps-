#!/usr/bin/env bash

SRVPORT=4499
RSPFILE=response

rm -f $RSPFILE
mkfifo $RSPFILE

get_api() {
	read -t 5 line || true
	echo $line
}

handleRequest() {
    # 1) Process the request
	get_api
	mod=`fortune`

	{
		printf 'HTTP/1.1 200 OK\r\n'
		printf 'Content-Type: text/html; charset=utf-8\r\n'
		printf 'Connection: close\r\n'
		printf '\r\n'
		printf '<pre>%s</pre>\n' "$(cowsay $mod)"
	} > "$RSPFILE"
}

prerequisites() {
	command -v cowsay >/dev/null 2>&1 &&
	command -v fortune >/dev/null 2>&1 &&
	command -v nc >/dev/null 2>&1 || 
		{ 
			echo "Install prerequisites."
			exit 1
		}
}

main() {
	prerequisites
	echo "Wisdom served on port=$SRVPORT..."

	while [ 1 ]; do
		cat $RSPFILE | nc -lN $SRVPORT | handleRequest
		sleep 0.01
	done
}

main
