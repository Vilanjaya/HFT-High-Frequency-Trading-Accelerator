// Market data processor for the Tang Nano 9K
module top (
    input  logic       clk,             // 27 MHz crystal
    input  logic       button,          // S1, low when pressed
    output logic [5:0] led,             // active low
    input  logic       uart_rx,
    output logic       uart_tx,
    output logic       tmds_clk_p,
    output logic       tmds_clk_n,
    output logic [2:0] tmds_d_p,
    output logic [2:0] tmds_d_n
);

    logic clk_5x, clk_pixel, clk_core, locked;
    clocks clocks (.clk_27m(clk), .*);

    // Each clock leaves reset on its own edge
    logic [3:0] pixel_reset = 4'hF, core_reset = 4'hF;
    always_ff @(posedge clk_pixel or negedge locked)
        if (!locked) pixel_reset <= 4'hF;
        else         pixel_reset <= {pixel_reset[2:0], 1'b0};
    always_ff @(posedge clk_core or negedge locked)
        if (!locked) core_reset <= 4'hF;
        else         core_reset <= {core_reset[2:0], 1'b0};

    // The button is read every 17 ms, so that bounces do not count
    logic [19:0] button_timer;
    logic [1:0]  button_sync;
    logic        pressed;
    logic [1:0]  selected;
    always_ff @(posedge clk_core) begin
        button_sync <= {button_sync[0], !button};
        if (core_reset[3]) begin
            button_timer <= 20'd0;
            pressed      <= 1'b0;
            selected     <= 2'd0;
        end else begin
            button_timer <= button_timer + 20'd1;
            if (button_timer == 0) begin
                pressed <= button_sync[1];
                if (button_sync[1] && !pressed) selected <= selected + 2'd1;
            end
        end
    end

    logic        cell_write, busy, all_trusted, any_damaged;
    logic [11:0] cell_address;
    logic [15:0] cell_data;
    market_system system (.clk(clk_core), .rst(core_reset[3]), .*);

    logic [9:0] x, y;
    logic       hsync, vsync, visible, frame_start;
    logic [7:0] red, green, blue;
    video_timing timing (.clk(clk_pixel), .reset(pixel_reset[3]), .*);

    // Characters cross from the core clock to the pixel clock inside this memory
    text_screen screen (
        .clk        (clk_pixel),
        .write_clk  (clk_core),
        .write      (cell_write),
        .write_addr (cell_address),
        .write_data (cell_data),
        .*
    );

    // The text screen takes three clocks
    logic [2:0] hsync_d, vsync_d, visible_d;
    always_ff @(posedge clk_pixel) begin
        hsync_d   <= {hsync_d[1:0], hsync};
        vsync_d   <= {vsync_d[1:0], vsync};
        visible_d <= pixel_reset[3] ? 3'b000 : {visible_d[1:0], visible};
    end

    hdmi_out hdmi (
        .reset   (pixel_reset[3]),
        .hsync   (hsync_d[2]),
        .vsync   (vsync_d[2]),
        .visible (visible_d[2]),
        .*
    );

    // LED 0 blinks while the board runs, LED 1 shows packets arriving,
    // LED 2 is on when all books are complete, LED 3 after any damage
    logic [25:0] blink;
    logic [21:0] activity;
    always_ff @(posedge clk_core) begin
        blink <= blink + 26'd1;
        if (busy)               activity <= '1;
        else if (activity != 0) activity <= activity - 22'd1;
    end
    assign led = ~{2'b00, any_damaged, all_trusted, activity != 0, blink[25]};

endmodule
