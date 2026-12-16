module pynq_z2_top (
    input logic clk,   // pin H16
    input logic sw0    // slide switch SW0, used as reset_n
);

    // CPU clock generated from the 125 MHz board clock by the Clocking Wizard
    // (clk_wiz_0: input 125 MHz, clk_out1 set in the IP, reset and locked disabled)
    logic cpu_clk;

    clk_wiz_0 u_clk_wiz_0 (
        .clk_in1(clk),
        .clk_out1(cpu_clk)
    );

    logic [31:0] dbg_pc;
    logic        dbg_rf_wr_en;
    logic [4:0]  dbg_rf_wr_addr;
    logic [31:0] dbg_rf_wr_data;
    logic        dbg_dmem_wr_en;
    logic [31:0] dbg_dmem_addr;
    logic [31:0] dbg_dmem_wr_data;

    top u_top (
        .clk(cpu_clk),
        .reset_n(sw0),

        .dbg_pc(dbg_pc),
        .dbg_rf_wr_en(dbg_rf_wr_en),
        .dbg_rf_wr_addr(dbg_rf_wr_addr),
        .dbg_rf_wr_data(dbg_rf_wr_data),
        .dbg_dmem_wr_en(dbg_dmem_wr_en),
        .dbg_dmem_addr(dbg_dmem_addr),
        .dbg_dmem_wr_data(dbg_dmem_wr_data)
    );

    // Probe 2:
    //   [37]    dbg_rf_wr_en
    //   [36:32] dbg_rf_wr_addr
    //   [31:0]  dbg_rf_wr_data

    // Probe 3:
    //   [64]    dbg_dmem_wr_en
    //   [63:32] dbg_dmem_addr
    //   [31:0]  dbg_dmem_wr_data

    // The ILA must sample on the same clock as the CPU
    ila_0 u_ila_0 (
        .clk(cpu_clk),
        .probe0(sw0),
        .probe1(dbg_pc),
        .probe2({dbg_rf_wr_en, dbg_rf_wr_addr, dbg_rf_wr_data}),
        .probe3({dbg_dmem_wr_en, dbg_dmem_addr, dbg_dmem_wr_data})
    );

endmodule
