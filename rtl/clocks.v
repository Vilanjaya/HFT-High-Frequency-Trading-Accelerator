// Makes the clocks from the 27 MHz crystal.
//   27 MHz / 3 * 14 = 126 MHz   (serial clock)
//   126 MHz / 5     = 25.2 MHz  (pixel clock: 800 * 525 * 60)
//   126 MHz / 2     = 63 MHz    (market data clock)
module clocks (
    input  wire clk_27m,
    output wire clk_5x,
    output wire clk_pixel,
    output wire clk_core,
    output wire locked
);

    // The SEL values are "divide by N+1". The PLL's internal oscillator
    // runs at 126 MHz * ODIV_SEL = 504 MHz.
    rPLL #(
        .FCLKIN    ("27"),
        .IDIV_SEL  (2),
        .FBDIV_SEL (13),
        .ODIV_SEL  (4),
        .DYN_SDIV_SEL (2),
        .DEVICE    ("GW1NR-9C")
    ) pll (
        .CLKIN    (clk_27m),
        .CLKOUT   (clk_5x),
        .LOCK     (locked),
        .CLKFB    (1'b0),
        .RESET    (1'b0),
        .RESET_P  (1'b0),
        .FBDSEL   (6'b0),
        .IDSEL    (6'b0),
        .ODSEL    (6'b0),
        .PSDA     (4'b0),
        .DUTYDA   (4'b0),
        .FDLY     (4'b0),
        .CLKOUTP  (),
        .CLKOUTD  (clk_core),
        .CLKOUTD3 ()
    );

    CLKDIV #(
        .DIV_MODE ("5"),
        .GSREN    ("false")
    ) divider (
        .HCLKIN (clk_5x),
        .RESETN (locked),
        .CALIB  (1'b1),
        .CLKOUT (clk_pixel)
    );

endmodule
