# Building Memory

In this lab we will use "real RAM/ROM" instead
of using the registers as proxy in the previous lab.

## TODO 1: Create the ROM and the RAM in Vivado

`computer.v` describes its memories as arrays of registers. On the FPGA we want real
memory blocks instead.

Each memory holds 32768 words of 16 bits: 15 address bits, like `pc` and
`addressM`. That is 512 Kbit per memory, so we use the *Block Memory
Generator*, which builds memories out of the FPGA's block RAM. Both have the same `clka`, `addra`,
`douta`, `wea` and `dina` ports.

### Create the project

1. Create a new RTL project for the Basys3 board (part `xc7a35tcpg236-1`).
2. Add these design sources: `top.v`, `hex_display.v`, `computer.v`,
   `cpu.v`, `alu.v`, `sixteen_bit_adder.v`, `full_adder.v`, `mux2_16.v` and
   `zero_negate.v`.
3. Add `top.xdc` as the constraints file.

### The program: a `.coe` file

The ROM IP is loaded with the program when Vivado generates it. It reads
the program from a `.coe` file. A `.coe` file is just the `.hack` file with
a header, and a comma after every word:

```
memory_initialization_radix=2;
memory_initialization_vector=
1110111010100000,
1110101010001000,
...
1110101010000111;
```

`programs/` already has a `.coe` file for every `.hack` file. For your own programs add the header and commas by hand.

### The ROM: `rom32k`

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

Before clicking *OK*, check the *Summary* tab: the *Read Latency* should be
**1 clock cycle**. (With the Primitives Output Register ticked, it is 2, and
the CPU would get every instruction one cycle late.) Click *OK*, then
*Generate* in the window that follows.

### The RAM: `ram32k`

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

Leave *Load Init File* unticked: every word starts at 0. Check that the
*Summary* says a read latency of 1 clock cycle, then click *OK* and
*Generate*.

A *Simple Dual Port RAM*
has a port A that only writes (`clka`, `wea`, `addra`, `dina`) and a port B
that only reads (`clkb`, `addrb`, `doutb`). We will see in TODO 2 that the
computer writes and reads at different times, possibly to different
addresses, so it needs both.

The Component Names matter: they are the module names you instantiate in
TODO 2. Both IPs now appear in the *Sources* window. Their ports are listed
in the instantiation template: *Sources* > *IP Sources* > `rom32k` >
*Instantiation Template* > `rom32k.veo`.

## TODO 2: Use them in `computer.v`

Now replace the arrays of registers in `computer.v` with the two IPs.

**The ROM.** Today, the ROM is read at the falling edge:

```verilog
always @(negedge clk) begin
    instruction <= rom[pc];
    ...
```

The IP is also read at a clock edge: `douta` shows the word at `addra` one
edge of `clka` after `addra` is given. To read at the falling edge, give
it the inverted clock, `~clk`:

```verilog
wire [0:15] instruction;   // was a reg: now the ROM drives it

rom32k rom (
    .clka(~clk),           // read at the falling edge
    .addra(pc),
    .douta(instruction)
);
```

Note the bit order. The IP's ports are `[14:0]` and `[15:0]`, while the
computer uses `[0:14]` and `[0:15]`. Verilog connects vectors bit by bit
from the left, so the MSB still goes to the MSB.

**The RAM.** Today, the RAM is written at the rising edge and read at the
falling edge:

```verilog
always @(negedge clk)
    inM <= ram[addressM];

always @(posedge clk)
    if (writeM) ram[addressM] <= outM;
```

Look carefully at `addressM` in these two lines. `addressM` is the `A`
register, and `A` changes at the rising edge. Take the instruction
`AM=M+1`: at the rising edge it writes `M+1` to `RAM[A]` using the *old*
`A`, and at the same time loads `M+1` into `A`. At the falling edge that
follows, the RAM reads `RAM[A]` using the *new* `A`. A single-port RAM
has one address, clocked by one clock, so it can't do both. Port A of
`ram32k` does the write, at the rising edge (`clka` is `clk`), and port B
does the read, at the falling edge (`clkb` is `~clk`):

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

Finally, delete what the IPs replace: the `rom` and `ram` arrays, the
`initial` block that clears them and calls `$readmemb`, the `ROM_FILE`
parameter, the `negedge` block, and the RAM write in the `posedge` block.
Keep the line that updates `ssd`: the display is not part of the RAM IP.

```verilog
always @(posedge clk)
    if (writeM && addressM == SSD_ADDRESS) ssd <= outM;
```

> **Question 1:** `computer.v` used to read `ROM_FILE` to load the program.
> Where does the program come from now? What do you have to do to run a
> different program?

> **Question 2:** Open the utilization report after implementation. How many
> block RAM tiles do the ROM and the RAM use? How many LUTs would one 32K x 16
> memory need if it were built from LUTs, given that a LUT holds 64 bits?

The testbenches keep using the register-based memories: iverilog can't
simulate Vivado IPs, and `tb_computer.v` loads a different program into
every computer, which a ROM IP can't do. So keep a copy of the original
`computer.v` if you want to run `make` again.

## TODO 3: Run it on the board

1. Make sure `top` is the top module, then click *Generate Bitstream*.
2. Open the *Hardware Manager* and program the board.

`./programs/Counter.coe` is the program you loaded into the ROM. See
`./programs/Counter.asm` to understand what it does.

