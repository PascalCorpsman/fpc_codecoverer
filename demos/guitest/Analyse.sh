#!/bin/bash
cd "$(dirname "$0")/../../visualizer" || exit 1
lazbuild -B CCV_Visualizer.lpi

if [[ ! -f CCV_Visualizer ]]; then
	echo "Error: CCV_Visualizer was not created."
	exit 1
fi

./CCV_Visualizer ../demos/guitest/project1.ccv

