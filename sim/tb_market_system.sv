// Sends batches.bin through the serial port, saves the replies, and draws the screen.
`timescale 1ns / 1ps

module tb_market_system;

    localparam int CLOCKS_PER_BIT = 8;      // much faster than the real port, to save time

    logic clk = 0, rst = 1;
    logic uart_rx = 1, uart_tx;
    logic [1:0] selected = 0;
    logic cell_write, busy, all_trusted, any_damaged;
    logic [11:0] cell_address;
    logic [15:0] cell_data;

    market_system #(.CLOCKS_PER_BIT(CLOCKS_PER_BIT)) dut (.*);

    always #5 clk = ~clk;

    logic pixel_clk = 0;
    always #13 pixel_clk = ~pixel_clk;
    logic [9:0] x, y;
    logic hsync, vsync, visible, frame_start;
    logic [7:0] red, green, blue;
    video_timing timing (.clk(pixel_clk), .reset(rst), .*);
    text_screen screen (.clk(pixel_clk), .write_clk(clk), .write(cell_write), .write_addr(cell_address),
                        .write_data(cell_data), .*);

    int replies;
    logic received;
    logic [7:0] reply;
    uart_rx #(.CLOCKS_PER_BIT(CLOCKS_PER_BIT)) pc (.clk(clk), .reset(rst), .rx(uart_tx), .valid(received), .data(reply));
    always @(negedge clk) if (received) $fwrite(replies, "%c", reply);

    task automatic send(input logic [7:0] data);
        logic [9:0] bits;
        bits = {1'b1, data, 1'b0};
        for (int i = 0; i < 10; i++) begin
            uart_rx = bits[i];
            repeat (CLOCKS_PER_BIT) @(posedge clk);
            #1;
        end
    endtask

    initial begin
        int file, picture;
        logic [31:0] size;
        logic [7:0] data;

        // Which share the price list shows. The button does this on the board.
        file = $fopen("selected.txt", "r");
        if (file != 0) begin
            void'($fscanf(file, "%d", selected));
            $fclose(file);
        end

        replies = $fopen("replies.bin", "wb");
        repeat (5) @(posedge clk);
        #1 rst = 0;
        repeat (5) @(posedge clk);

        file = $fopen("batches.bin", "rb");
        while ($fread(size, file) == 4) begin
            for (int i = 0; i < size; i++) begin
                void'($fread(data, file));
                send(data);
            end
            repeat (20) @(posedge clk);
            wait (dut.usb.receive != 3'd4);         // 4 = replying
            repeat (20 * CLOCKS_PER_BIT) @(posedge clk);
        end
        $fclose(replies);

        repeat (12000) @(posedge clk);              // let the screen catch up
        picture = $fopen("screen.ppm", "wb");
        $fwrite(picture, "P6 640 480 255\n");
        @(posedge pixel_clk iff frame_start);
        repeat (2) @(posedge pixel_clk);
        for (int row = 0; row < 480; row++)
            for (int column = 0; column < 800; column++) begin
                @(negedge pixel_clk);
                if (column < 640) $fwrite(picture, "%c%c%c", red, green, blue);
            end
        $fclose(picture);
        $finish;
    end
endmodule
