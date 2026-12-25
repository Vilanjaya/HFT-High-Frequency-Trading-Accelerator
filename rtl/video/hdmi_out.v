// Encodes the three colours and sends them out of the HDMI connector.
// This is a DVI style signal: picture only, no sound.
module hdmi_out (
    input  wire       clk_pixel,
    input  wire       clk_5x,
    input  wire       reset,
    input  wire [7:0] red,
    input  wire [7:0] green,
    input  wire [7:0] blue,
    input  wire       hsync,
    input  wire       vsync,
    input  wire       visible,
    output wire       tmds_clk_p,
    output wire       tmds_clk_n,
    output wire [2:0] tmds_d_p,
    output wire [2:0] tmds_d_n
);

    wire [9:0] code_blue, code_green, code_red;

    // The sync signals always travel on the blue channel
    tmds_encoder enc_blue (
        .clk(clk_pixel), .reset(reset), .data(blue),
        .control({vsync, hsync}), .visible(visible), .code(code_blue)
    );
    tmds_encoder enc_green (
        .clk(clk_pixel), .reset(reset), .data(green),
        .control(2'b00), .visible(visible), .code(code_green)
    );
    tmds_encoder enc_red (
        .clk(clk_pixel), .reset(reset), .data(red),
        .control(2'b00), .visible(visible), .code(code_red)
    );

    // The clock pair is just another channel sending five ones, five zeros
    serializer ser_clk   (clk_pixel, clk_5x, reset, 10'b0000011111, tmds_clk_p,  tmds_clk_n);
    serializer ser_blue  (clk_pixel, clk_5x, reset, code_blue,      tmds_d_p[0], tmds_d_n[0]);
    serializer ser_green (clk_pixel, clk_5x, reset, code_green,     tmds_d_p[1], tmds_d_n[1]);
    serializer ser_red   (clk_pixel, clk_5x, reset, code_red,       tmds_d_p[2], tmds_d_n[2]);

endmodule


// Sends 10 bits per pixel clock, lowest bit first, on a differential pair
module serializer (
    input  wire       clk_pixel,
    input  wire       clk_5x,
    input  wire       reset,
    input  wire [9:0] word,
    output wire       out_p,
    output wire       out_n
);

    wire bit_out;

    OSER10 #(
        .GSREN ("false"),
        .LSREN ("true")
    ) oser (
        .Q     (bit_out),
        .D0    (word[0]), .D1 (word[1]), .D2 (word[2]), .D3 (word[3]), .D4 (word[4]),
        .D5    (word[5]), .D6 (word[6]), .D7 (word[7]), .D8 (word[8]), .D9 (word[9]),
        .PCLK  (clk_pixel),
        .FCLK  (clk_5x),
        .RESET (reset)
    );

    ELVDS_OBUF buffer (.I(bit_out), .O(out_p), .OB(out_n));

endmodule
