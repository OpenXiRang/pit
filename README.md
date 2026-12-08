# pit

Intel 8254 Programmable Interval Timer (PIT) IP (`RegIf` APB4 slave).

## Features

- 3 or 4 independent 16-bit down-counters (`channels`) supporting Mode 0 (interrupt on terminal count), Mode 2 (rate generator), and Mode 3 (square wave).
- `CTRL` counter-latch and mode control (`0x10`), gate input register (`0x1C`), and optional channel 2 PC speaker output (`speaker` feature).
