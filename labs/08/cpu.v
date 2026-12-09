`timescale 1ns / 1ps

// Hack CPU (Nisan & Schocken, section 5.2.2, figure 5.8): the A, D and PC
// registers, the ALU, and the control logic that decodes the instruction.
// Every instruction takes one clock cycle.
//
//   inM          value of RAM[A] (M), read combinationally by computer.v
//   outM         ALU output, the value written to RAM[A]
//   writeM       write outM to RAM[addressM] at the next rising edge
//   addressM     A register (15 bits)
//   pc           address of the next instruction in ROM (15 bits)
//
// reset = 1 sets pc to 0 at the next rising edge.
//
// Bit ordering: index 0 is the MSB, so the instruction reads left to right
// exactly as the assembler prints it (figure 4.5):
//
//   A-instruction:  0 v v v v v v v v v v v v v v v      A = v
//   C-instruction:  1 1 1 a c c c c c c d d d j j j      dest = comp ; jump
//   index:          0 1 2 3 4 5 6 7 8 9 . . 12 . . 15
//
//   instruction[0]      0 = A-instruction, 1 = C-instruction
//   instruction[3]      a:  ALU y input is A (a = 0) or M (a = 1)
//   instruction[4:9]    c1..c6 = zx nx zy ny f no
//   instruction[10:12]  d1 d2 d3: store the ALU output in A, D, M
//   instruction[13:15]  j1 j2 j3: jump if out < 0, out = 0, out > 0
module cpu(
    input         clk,
    input         reset,
    input  [0:15] instruction,
    input  [0:15] inM,
    output [0:15] outM,
    output        writeM,
    output [0:14] addressM,
    output [0:14] pc
    );

    reg  [0:15] A = 16'b0;
    reg  [0:15] D = 16'b0;
    reg  [0:14] PC = 15'b0;

    // Control signals (the "c" inputs in figure 5.8)
    wire        is_c;           // 1 for a C-instruction
    wire        a_from_alu;     // A register input: ALU output (1) or instruction (0)
    wire        load_a;         // write the A register
    wire        use_m;          // ALU y input: M (1) or A (0)
    wire [0:5]  alu_ctrl;       // zx nx zy ny f no
    wire        load_d;         // write the D register
    wire        jump;           // PC = A instead of PC + 1

    wire [0:15] a_in, y, alu_out;
    wire        zr, ng;         // ALU output is 0 / negative
    wire        pos;            // ALU output is strictly positive

    // ---------------- Control logic ----------------

    assign is_c = instruction[0];

    // A gets the instruction itself for @value, the ALU output for dest A.
    assign a_from_alu = is_c;
    assign load_a     = ~is_c | instruction[10];

    // comp field. These are only used by C-instructions: an A-instruction
    // writes neither D nor M and never jumps, so the ALU result is ignored.
    assign use_m    = instruction[3];
    assign alu_ctrl = instruction[4:9];

    // dest field
    assign load_d = is_c & instruction[11];
    assign writeM = is_c & instruction[12];

    // jump field
    assign pos  = ~(zr | ng);
    assign jump = is_c & ((instruction[13] & ng) |
                          (instruction[14] & zr) |
                          (instruction[15] & pos));

    // ---------------- Datapath ----------------

    // ALU y input: A or M
    mux2_16 select_y (
        .a(A),
        .b(inM),
        .sel(use_m),
        .out(y)
    );

    alu alu (
        .x(D),
        .y(y),
        .zx(alu_ctrl[0]),
        .nx(alu_ctrl[1]),
        .zy(alu_ctrl[2]),
        .ny(alu_ctrl[3]),
        .f(alu_ctrl[4]),
        .no(alu_ctrl[5]),
        .out(alu_out),
        .zr(zr),
        .ng(ng)
    );

    // A register input: the instruction (@value) or the ALU output
    mux2_16 select_a (
        .a(instruction),
        .b(alu_out),
        .sel(a_from_alu),
        .out(a_in)
    );

    always @(posedge clk) begin
        if (load_a) A <= a_in;
        if (load_d) D <= alu_out;

        if (reset)     PC <= 15'b0;
        else if (jump) PC <= A[1:15];
        else           PC <= PC + 1'b1;
    end

    assign outM     = alu_out;
    assign addressM = A[1:15];
    assign pc       = PC;
endmodule
