# CCV Visualizer

As side product the Code Coverage measurement system can also trace the duration and occurance of all called methods, to access this information the CCV_Visualizer application can be used.

Start it with a .ccv file as parameter, drop the file onto the window or use the button "Load .ccv ...".

- **Coverage**: percentage for each unit, below each method with number of calls and duration (including the called methods). Click on a column title to sort, select a unit to see only its methods.
- **Timeline**: which method was active at which time, "Start method" selects from where on (each thread has its own timeline, starting with the method that is executed by the thread).
- **Problems**: only visible if the recording is incomplete, e.g. because a thread was killed.
- `F5` reads the file again after the project was executed once more.

![CCV Visualizer showing the Coverage tab with per-unit coverage, method filters, call counts, and timings](../doc/ccv_visualizer_preview.png)