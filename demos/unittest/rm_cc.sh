#!/bin/bash
cd "$(dirname "$0")/../../cli" || exit 1
lazbuild -B CodeCoverrer.lpi

if [[ ! -f CodeCoverrer ]]; then
	echo "Error: CodeCoverrer was not created."
	exit 1
fi

./CodeCoverrer ../demos/unittest/fpcunitproject1.lpi del

