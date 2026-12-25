// Plays packets.bin into market_core and writes every result to results.txt.
// The results are compared with the Python model by run.py.
`timescale 1ns / 1ps

module tb_market_core;

    logic clk = 0, rst = 1;
    logic in_valid = 0, in_last = 0;
    logic [7:0] in_data = 0;
    logic id_write = 0, base_write = 0;
    logic [4:0] id_address = 0;
    logic [7:0] id_data = 0;
    logic [1:0] base_symbol = 0;
    logic [31:0] base_data = 0;

    logic result_valid, result_trusted, result_outside, result_fault;
    logic [1:0] result_symbol;
    logic [7:0] result_delay;
    logic [3:0] trusted;
    logic [7:0] best_valid;
    logic [9:0] best_level [8];
    logic [23:0] best_quantity [8];
    logic view_request = 0, view_done;
    logic [12:0] view_address = 0;
    logic [23:0] view_quantity;
    logic [23:0] packets, messages, updates, damaged, missed, repeats;
    logic [7:0] shortest_delay, longest_delay;

    market_core dut (.*);

    always #5 clk = ~clk;

    int results;
    logic random_views = 1;

    function automatic string side(int index);
        return best_valid[index] ? $sformatf("%0d %0d", best_level[index], best_quantity[index]) : "- -";
    endfunction

    always @(negedge clk)
        if (result_valid)
            $fdisplay(results, "%0d %0d %0d %0d %s %s %0d", result_symbol, result_trusted, result_outside,
                      result_fault, side({result_symbol, 1'b0}), side({result_symbol, 1'b1}), result_delay);

    // Read random levels all the time, as the screen does. It must not disturb the book.
    always @(posedge clk) begin
        #1;
        if (random_views && (view_done || !view_request)) begin
            view_request = $urandom_range(3) != 0;
            view_address = $urandom;
        end
    end

    // The book must not depend on what is in its memory at the start
    initial begin
        for (int i = 0; i < 8192; i++) dut.book.quantity[i] = $urandom;
        for (int i = 0; i < 256; i++) dut.book.used[i] = $urandom;
    end

    initial begin
        int file, size, pauses;
        logic [63:0] id;
        logic [31:0] base;
        byte unsigned low, high;

        pauses = $test$plusargs("pauses");
        results = $fopen("results.txt", "w");

        repeat (3) @(posedge clk);
        file = $fopen("symbols.txt", "r");
        for (int s = 0; s < 4; s++) begin
            if ($fscanf(file, "%d %d", id, base) != 2) $fatal(1, "symbols.txt is wrong");
            for (int i = 0; i < 8; i++) begin
                #1 id_write = 1; id_address = {s[1:0], i[2:0]}; id_data = id[8*i +: 8];
                @(posedge clk);
            end
            #1 id_write = 0; base_write = 1; base_symbol = s[1:0]; base_data = base;
            @(posedge clk);
            #1 base_write = 0;
        end
        $fclose(file);
        #1 rst = 0;

        file = $fopen("packets.bin", "rb");
        while ($fread(low, file) == 1) begin
            void'($fread(high, file));
            size = {high, low};
            for (int i = 0; i < size; i++) begin
                while (pauses && $urandom_range(3) == 0) begin
                    in_valid = 0; in_last = $urandom; in_data = $urandom;
                    @(posedge clk); #1;
                end
                void'($fread(in_data, file));
                in_valid = 1;
                in_last = i == size - 1;
                @(posedge clk); #1;
            end
        end
        in_valid = 0;
        repeat (20) @(posedge clk);
        $fdisplay(results, "end %0d %0d %0d %0d %0d %0d %0d %0d", packets, messages, updates, damaged,
                  missed, repeats, shortest_delay, longest_delay);

        // Every level that is not empty
        random_views = 0;
        for (int i = 0; i < 8192; i++) begin
            view_request = 0;
            repeat (3) @(posedge clk);
            #1 view_address = i[12:0]; view_request = 1;
            @(posedge view_done);
            #1 if (view_quantity != 0) $fdisplay(results, "level %0d %0d", i, view_quantity);
        end
        $fclose(results);
        $finish;
    end
endmodule
