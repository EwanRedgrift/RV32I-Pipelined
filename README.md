# RV32I Pipelined Processor

A five-stage pipelined RISC-V (RV32I) processor written in SystemVerilog. I verified it in simulation, then synthesized and implemented it with AMD Vivado and ran it on a real FPGA (a PYNQ-Z2), where it matches the simulation cycle for cycle.

It started life as a single-cycle processor, which I built by following Yoav Dror's Udemy course on designing a RISC-V CPU (the course has since been taken down; [his Udemy profile](https://www.udemy.com/user/yoav-dror/)). The single-cycle core runs the RV32I base integer instructions and was the foundation for everything here. I then converted it into a five-stage pipeline, added hazard handling, and took it through synthesis, timing analysis and hardware testing.

*Digital Design and Computer Architecture* by Sarah L. Harris and David Money Harris was a big help throughout, both for understanding how the processor works and for pipelining it (see [References](#references)).

![RV32I pipeline schematic](docs/images/rv32i_schematic.svg)

## How it works

The processor uses the classic five stages:

1. **IF (Fetch):** read the instruction at the PC from instruction memory.
2. **ID (Decode):** decode the instruction, generate control signals, read the register file.
3. **EX (Execute):** run the ALU, compare branch operands, and work out branch and jump targets.
4. **MEM (Memory):** load from or store to data memory.
5. **WB (Write back):** write the result to the register file.

Four pipeline registers (IF/ID, ID/EX, EX/MEM, MEM/WB) sit between the stages. Each one carries a **valid bit**, so an instruction that has been flushed or turned into a bubble moves through the pipeline without writing anything.

The schematic above shows every module in `top.sv`, the logic written directly in `top.sv` (muxes, adders, gates and the PC register), and the signals between them, using the names from the RTL. The editable version is [`docs/rv32i_schematic.xml`](docs/rv32i_schematic.xml).

### Supported instructions

All RV32I computational, memory and control-flow instructions:

| Type | Instructions |
|---|---|
| R-type | `add` `sub` `and` `or` `xor` `sll` `srl` `sra` `slt` `sltu` |
| I-type ALU | `addi` `andi` `ori` `xori` `slli` `srli` `srai` `slti` `sltiu` |
| Loads | `lb` `lh` `lw` `lbu` `lhu` |
| Stores | `sb` `sh` `sw` |
| Branches | `beq` `bne` `blt` `bge` `bltu` `bgeu` |
| Jumps | `jal` `jalr` |
| Upper immediate | `lui` `auipc` |

`fence`, `ecall`, `ebreak` and the CSR instructions are not implemented.

## Hazard handling

Pipelining means several instructions are in flight at once, so the processor has to deal with instructions that depend on each other.

### Data hazards: forwarding

If an instruction needs a register that an earlier instruction has not written back yet, the value is **forwarded** (bypassed) straight to the ALU instead of waiting for it to reach the register file. The forwarding unit compares the source registers of the instruction in EX with the destination registers of the instructions in MEM and WB:

- **EX/MEM forwarding:** the result from the instruction one ahead (the ALU result, an immediate for `lui`, or PC+4 for `jal`/`jalr`).
- **MEM/WB forwarding:** the final write-back value from the instruction two ahead.

When both match, the newer EX/MEM value wins. Writes to `x0` are never forwarded. The forwarded values also feed the branch comparator and the store data, so branches and stores see up-to-date registers.

The register file also has a **write-through bypass**: if WB writes a register in the same cycle that ID reads it, ID gets the new value. That covers the instruction three ahead.

### Load-use hazards: one-cycle stall

A load's data is only available at the end of MEM, too late to forward into an instruction that is already in EX. When the hazard unit sees a load in EX whose destination is used by the instruction in ID, it **stalls for one cycle**: it holds the PC and IF/ID and inserts a bubble into ID/EX. The loaded value is then forwarded from MEM/WB.

The hazard unit only stalls when the instruction in ID actually reads the register (based on its instruction type), so instructions such as `lui` and `jal` don't cause unnecessary stalls.

### Control hazards: predict not-taken with flushing

The processor always keeps fetching the next sequential instruction, which amounts to **static "predict not-taken"** branch handling (no branch predictor hardware). Branches and jumps are resolved in EX:

- **Branch not taken:** the instructions already fetched were the right ones, so there is no penalty.
- **Branch taken, `jal`, or `jalr`:** the PC is redirected to the target and the two wrongly fetched instructions in IF/ID and ID/EX are **flushed**. This costs 2 cycles.

### Structural hazards

Instruction memory and data memory are separate (Harvard style), so fetch and load/store never compete for a memory port.

## Repository layout

```
src/                 RTL (top.sv and all modules) and the simulation testbench
programs/            Test programs: assembly (.asm) and machine code (.mem)
fpga/pynz_z2/        PYNQ-Z2 board wrapper (clock wizard + ILA) and constraints
docs/                Schematic, ILA screenshots and captured data
```

## Simulation

The design was developed and verified in ModelSim with `src/test_bench.sv`. To run a different program, copy its `.mem` file over `src/machine_code.mem`.

Test programs:

- **Bubble sort:** sorts `7, 2, 9, 4` in memory (largest first, so the result is `9, 7, 4, 2`).
- **Fibonacci:** stores the first ten Fibonacci numbers, `0, 1, 1, 2 … 34`.
- **Max value:** finds the largest value in an array and stores it (`42`).

Each program ends with `jal x0, 0`, a jump to itself, so the processor halts in a clean loop instead of running past the end of the program.

The bubble sort run in ModelSim, showing the four words of **data memory** that hold the array (addresses `0x00` to `0x0C`) over the whole program:

![ModelSim waveform of data memory during bubble sort](docs/images/modelsim_bubble_sort_final_swap.png)

The red section at the start is `X`: memory that has not been written yet. The program then writes the array `7, 2, 9, 4`, and each later change is one swap:

1. Pass 1 swaps the values at `0x04` and `0x08` (2 and 9), then at `0x08` and `0x0C` (9 and 4).
2. Pass 2 swaps the values at `0x00` and `0x04` (7 and 9).
3. The final state is `9, 7, 4, 2`.

That last swap is the same moment captured on the FPGA under [Hardware verification](#hardware-verification).

### A note on tools

I simulated in **ModelSim** and synthesized in **AMD Vivado**. That might look like an odd mix, but I wanted to learn both. Vivado also has its own simulator, so the whole flow could be done in Vivado alone.

## Running on an FPGA

I synthesized and implemented the design with AMD Vivado for the **PYNQ-Z2** (Zynq-7020, `xc7z020clg400-1`).

![The PYNQ-Z2 running the processor](docs/images/pynq_z2_setup.jpeg)

The CPU itself only needed two small changes to be synthesizable:

- **Debug outputs on `top`:** the program counter, register writes and memory writes. Without any outputs, Vivado optimizes the whole processor away.
- **A smaller data memory** (64 bytes), which is plenty for the test programs.

A board-level wrapper (`fpga/pynz_z2/pynq_z2_top.sv`) adds:

- a **Clocking Wizard**, which generates the CPU clock from the board's 125 MHz oscillator
- an **Integrated Logic Analyzer (ILA)**, which records the debug signals on the real hardware
- **switch SW0** as the active-low reset

### Timing

Static timing analysis (post-route, default Vivado strategies):

| | |
|---|---|
| Maximum frequency | about **98–100 MHz** |
| Critical path | EX/MEM `rd` → forwarding → branch compare → PC redirect → IF/ID flush |
| Clock used for hardware tests | **90 MHz** (all timing constraints met) |

Fmax varies slightly with the program loaded. The instruction memory is a ROM that Vivado optimizes into the surrounding logic, so each program produces a slightly different circuit.

<!-- TODO: add LUT / FF counts from the u_top row of the hierarchical utilization report -->

### Hardware verification

Each test program was run on the board at 90 MHz and captured with the ILA. Every capture matches the ModelSim simulation **cycle for cycle**, including forwarding, load-use stalls, branch flushes and the final halt:

| Program | Result on hardware | Cycles matching simulation |
|---|---|---|
| Bubble sort | `9, 7, 4, 2` | 1,014 / 1,014 |
| Fibonacci | `0, 1, 1, 2, 3, 5, 8, 13, 21, 34` | 1,015 / 1,015 |
| Max value | `42` at address 24 | 1,015 / 1,015 |

### Performance (CPI)

Cycles per instruction (CPI) for each test program, counted from the first instruction fetch after reset until the halting `jal x0, 0` reaches write-back.

| Program | Instructions | Cycles | CPI | Load-use stalls | Branches/jumps taken |
|---|---:|---:|---:|---:|---:|
| Bubble sort | 102 | 144 | 1.41 | 6 | 17 |
| Fibonacci | 90 | 112 | 1.24 | 0 | 10 |
| Max value | 60 | 91 | 1.52 | 5 | 12 |

An ideal five-stage pipeline approaches a CPI of 1. Every extra cycle here comes from one of three places:

```
Cycles = Instructions + 4 (pipeline fill) + Load-use stalls + 2 × (Branches/jumps taken − 1)
```

The `− 1` is the halting jump: the program counts as finished when it writes back, so its own flush isn't included. Fibonacci has the lowest CPI because it never loads from memory, so it has no stalls. Max value has the highest because its loop is short and every pass has both a load-use stall (`lw` straight into `blt`) and at least one taken jump.

The cycle counts match the ILA captures in [`docs/data/`](docs/data/): in each one, the halting jump writes back exactly that many cycles after the first fetch.

### Reading the ILA captures

The ILA records the CPU's debug outputs once per clock cycle, directly from the FPGA. The x-axis is the sample number (one sample per 90 MHz clock cycle), and the trigger fires when SW0 releases reset. Each capture shows:

| Signal | What it shows |
|---|---|
| `dbg_rf_wr_en`, `dbg_rf_wr_addr`, `dbg_rf_wr_data` | A register write in the WB stage: whether it happens, which register, and the value |
| `dbg_dmem_wr_en`, `dbg_dmem_addr`, `dbg_dmem_wr_data` | A store in the MEM stage: whether it happens, the byte address, and the value |
| `dbg_pc` | The address being fetched (hidden in some screenshots to save space) |

The data and address signals always show *something*, because each stage always outputs a value. Only the cycles where the matching enable (`dbg_rf_wr_en` or `dbg_dmem_wr_en`) is high are real writes.

#### Bubble sort: the final swap

![ILA capture of the final bubble sort swap](docs/images/ila_bubble_sort_final_swap.png)

This is the last swap of the sort, the moment the array becomes `9, 7, 4, 2`. Just before it, the two neighbouring elements are loaded into registers (`x18 = 7`, `x19 = 9`). The comparison finds them out of order, and on the next two cycles `dbg_dmem_wr_en` goes high to store them back swapped: **9 to address 0**, then **7 to address 4**. The loads feed the comparison straight away, so this short window exercises load-use stalls, forwarding and a branch decision. It matches the last swap in the [ModelSim waveform](#simulation) of data memory.

#### Fibonacci: the last value and the halt

![ILA capture of the end of the Fibonacci program](docs/images/ila_fibonacci_final_store_halt.png)

The final loop iteration. The `add` writes the tenth Fibonacci number, **34**, into `x15` (sample 105). Two cycles later it is **stored to address 36** (sample 107), completing the sequence `0, 1, 1, 2 … 34` at addresses 0 to 36. The loop counter (`x13`) then reaches 10, the loop branch is not taken, and the CPU reaches the `jal x0, 0` halt. From that point the only register writes are the jump writing its return address to `x0`, which is ignored, and no more stores happen.

#### Max value: storing the result

![ILA capture of the max value result](docs/images/ila_max_value_result_store.png)

The end of the search. The last array element (**17**) is loaded and compared with the current maximum (42), and since it is smaller, the maximum is not updated. The loop then exits and the result is stored: `dbg_dmem_wr_en` pulses high with **42 written to address 24**. Earlier in the same capture, the program first writes the test array `9, -21, 15, -3, 42, 17` to addresses 0 to 20, so the search also has to handle negative numbers.

The full captures are in [`docs/data/`](docs/data/) as CSV files.

## What went wrong

Most of my time went into understanding how a pipeline actually behaves, and then debugging it.

**Building the pipeline**

- **Thinking in stages.** Up to five instructions are in flight at once, each in a different stage, so a signal like `rd_addr` only means something once you know which stage it comes from. Many of my bugs came from wiring the hazard and forwarding units to the wrong stage's signals.
- **Forwarding the wrong thing.** My first forwarding unit also chose the ALU inputs, so branches jumped to `pc + rs2` instead of `pc + imm`. It forwarded the ALU result even for `lui` and `jal`, and stores wrote a stale value. Splitting "which register value is newest" from "what the ALU uses" fixed all three.
- **A hazard three instructions apart.** Forwarding doesn't cover a result in WB that the instruction in ID is reading from the register file at the same time. The register file needed a write-through bypass.
- **Small bugs.** Missing brackets in the hazard unit (`&&` binds tighter than `||`) caused stalls for no reason. `jalr` decoded as a byte load as well as a jump. The first instruction after reset was skipped.

**Getting it onto the FPGA**

- **Vivado deleted my CPU.** `top` had no outputs, so synthesis removed the whole processor. Adding debug outputs fixed it.
- **Code that only works in simulation.** Flushes written inside the asynchronous reset condition simulated correctly but don't describe real hardware, so they had to be split out.
- **Programs that never stopped.** Ending with a `nop` let the CPU run into uninitialized memory and execute garbage. Ending each program with `jal x0, 0` fixed it.
