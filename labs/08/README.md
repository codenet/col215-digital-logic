# Building Memory

In this lab, we use "real RAM/ROM" to store data and instructions. In general, RAM/ROM can store more bytes than registers. But, we build this lab with same-sized RAM/ROM as registers in the previous lab, so that the rest of the verilog files do not have to change.

## TODO 1: Create the ROM and the RAM in Vivado

`computer.v` described its memories as arrays of registers. On the FPGA, we now want to use real memory blocks instead.

Just like `rom` and `ram` *registers* in the previous lab, our now actual RAM and ROM will hold 32768 words of 16 bits each: i.e., 15 address bits ($32768=2^{15}$). Just like the previous lab, ROM will be read via the `pc` register and RAM will be read/written via the `addressM` register.

### Create the project

1. Create a new RTL project for the Basys3 board (part `xc7a35tcpg236-1`).
2. Add the given design sources: `top.v`, `hex_display.v`, `computer.v`, `cpu.v`, `alu.v`, `sixteen_bit_adder.v`, `full_adder.v`, `mux2_16.v` and
   `zero_negate.v`.
3. Add `top.xdc` as the constraints file.

### The program is now a `.coe` file

The ROM will be loaded with our executable program from a `.coe` file. A `.coe` file is just the `.hack` file with a header, and a comma after every word:

```
memory_initialization_radix=2;
memory_initialization_vector=
1110111010100000,
1110101010001000,
...
1110101010000111;
```

`programs/` already has a `.coe` file for every `.hack` file. For your own programs from the previous lab, you can add the header and commas by hand to create `.coe` files.

### Creating the ROM: `rom32k`

In the *Project Manager*, open the *IP Catalog*, then search *Block Memory Generator*. Double Click *Block Memory Generator* to create new memory. Set following options:

| Tab            | Setting                        | Value                   |
|----------------|--------------------------------|-------------------------|
| (top)          | Component Name                 | `rom32k`                |
| Basic          | Memory Type                    | Single Port ROM         |
| Port A Options | Port A Width                   | 16                      |
|                | Port A Depth                   | 32768                   |
|                | Enable Port Type               | Always Enabled          |
|                | Primitives Output Register     | unticked                |
| Other Options  | Load Init File                 | ticked                  |
|                | Coe File                       | `programs/Counter.coe`  |
|                | Fill Remaining Memory Locations| ticked, value 0         |

Before clicking *OK*, check the *Summary* tab: the *Read Latency* should be **1 clock cycle**. (With the Primitives Output Register ticked, it is 2, and the CPU would get every instruction one cycle late, requiring more changes to our CPU design.) Click *OK*, then *Generate* in the window that follows.

This step generates a ROM block initialised with the `programs/Counter.coe` file. `rom32k.xci` will now be visible in the Sources tab, under Design Sources. You can navigate to *Sources* > *IP Sources* > `rom32k` > *Instantiation Template* > `rom32k.veo` to see their interface:

```verilog
INST_TAG
rom32k your_instance_name (
  .clka(clka),    // input wire clka
  .addra(addra),  // input wire [14 : 0] addra
  .douta(douta)  // output wire [15 : 0] douta
);
```

This says that the `rom32k` module expects a clock `clka`, a 15-bit address `addra` and outputs a 16-bit data `douta`.

### Creating the RAM: `ram32k`

Open the *Block Memory Generator* again, and set:

| Tab            | Setting                        | Value                   |
|----------------|--------------------------------|-------------------------|
| (top)          | Component Name                 | `ram32k`                |
| Basic          | Memory Type                    | Simple Dual Port RAM    |
| Port A Options | Port A Width                   | 16                      |
|                | Port A Depth                   | 32768                   |
|                | Enable Port Type               | Always Enabled          |
| Port B Options | Port B Width                   | 16                      |
|                | Enable Port Type               | Always Enabled          |
|                | Primitives Output Register     | unticked                |

Leave *Load Init File* unticked: every word starts at 0. Check that the *Summary* again says that the read latency is 1 clock cycle, then click *OK* and *Generate*.

You can navigate to *Sources* > *IP Sources* > `ram32k` > *Instantiation Template* > `ram32k.veo` to see the RAM interface:

```
INST_TAG
ram32k your_instance_name (
  .clka(clka),    // input wire clka
  .wea(wea),      // input wire [0 : 0] wea
  .addra(addra),  // input wire [14 : 0] addra
  .dina(dina),    // input wire [15 : 0] dina
  .clkb(clkb),    // input wire clkb
  .addrb(addrb),  // input wire [14 : 0] addrb
  .doutb(doutb)  // output wire [15 : 0] doutb
);
```

A *Simple Dual Port RAM* has two ports, named A and B. Port A writes 16-bit data `dina` at the 15-bit address `addra` during the rising edge of the clock `clka` when write is enabled on the wire `wea`. Port B reads 16-bit data `doutb` at the 15-bit address `addrb` during the rising edge of the clock `clkb`. We will see in TODO 2 that our computer writes and reads at different times, possibly to different addresses, so we initialised a dual port RAM.

> Ensure that you use the Component Names `rom32k` and `ram32k` respectively. These module names will be instantiated in TODO 2.

## TODO 2: Use RAM and ROM in `computer.v`

In this step, we replace the arrays of registers in `computer.v` from the previous lab with the actual RAM and ROM.

Previous, the ROM was read at the falling edge:

```verilog
always @(negedge clk) begin
    instruction <= rom[pc];
    ...
```

To read at the falling edge, we inverted the clock, `~clk`. Replace the above code with following:

```verilog
wire [0:15] instruction;   // was a reg: now the ROM drives it

rom32k rom (
    .clka(~clk),           // read at the falling edge
    .addra(pc),
    .douta(instruction)
);
```

Similarly, previously the RAM was written at the rising edge and it was read at the falling edge:

```verilog
always @(negedge clk)
    inM <= ram[addressM];

always @(posedge clk)
    if (writeM) ram[addressM] <= outM;
```

For example, when the CPU ran the instruction `AM=M+1` (refer Hack instructions from previous lab). At the rising edge, it writes `M+1` to `RAM[A]` using the *old* `A`. At the following edge, it loads `M+1` into `A`. Therefore, similarly in this lab, we use Port A of `ram32k` to do the write at the rising edge (`clka` is `clk`), and we use port B to do the read at the falling edge (`clkb` is `~clk`):

```verilog
wire [0:15] inM;           // was a reg: now the RAM drives it

ram32k ram (
    // port A: write, at the rising edge
    .clka(clk),
    .wea(writeM),
    .addra(addressM),
    .dina(outM),
    // port B: read, at the falling edge
    .clkb(~clk),
    .addrb(addressM),
    .doutb(inM)
);
```
Finally, delete all the old code related to `rom` and `ram` arrays. 

> **Question 1:** `computer.v` used to read `ROM_FILE` to load the program.
> Where does the program come from now? What do you have to do to run a
> different program?

> **Question 2:** Open the utilization report after implementation. How many
> block RAM tiles do the ROM and the RAM use? How many LUTs would one 32K x 16
> memory need if it were built from LUTs, given that a LUT holds 64 bits?

## TODO 3: Run it on the board

1. Make sure `top` is the top module, then click *Generate Bitstream*.
2. Open the *Hardware Manager* and program the board.

`./programs/Counter.coe` is the program you loaded into the ROM. See `./programs/Counter.asm` to understand what it does.

