// Everything that runs on the 63 MHz clock
module market_system #(
    parameter CLOCKS_PER_BIT = 63       // 1 Mbaud
) (
    input  logic        clk,
    input  logic        rst,
    input  logic        uart_rx,
    output logic        uart_tx,
    input  logic [1:0]  selected,

    output logic        cell_write,
    output logic [11:0] cell_address,
    output logic [15:0] cell_data,
    output logic        busy,
    output logic        all_trusted,
    output logic        any_damaged
);

    logic        core_reset, in_valid, in_last, setting_write;
    logic [7:0]  in_data, setting_data;
    logic [1:0]  setting_symbol;
    logic [4:0]  setting_byte;

    logic        result_valid, result_trusted, result_outside, result_fault;
    logic [1:0]  result_symbol;
    logic [7:0]  result_delay;
    logic [3:0]  trusted;
    logic [7:0]  best_valid;
    logic [9:0]  best_level [8];
    logic [23:0] best_quantity [8];
    logic        view_request, view_done;
    logic [12:0] view_address;
    logic [23:0] view_quantity;
    logic [23:0] packets, messages, updates, damaged, missed, repeats;
    logic [7:0]  shortest_delay, longest_delay;

    // Setting bytes 0 to 7 are the security ID, 8 to 11 the base price
    logic [23:0] base_start;
    always_ff @(posedge clk)
        if (setting_write && setting_byte >= 8 && setting_byte < 11)
            base_start <= {setting_data, base_start[23:8]};

    logic [2:0] bid, offer;
    assign bid   = {result_symbol, 1'b0};
    assign offer = {result_symbol, 1'b1};

    usb_link #(.CLOCKS_PER_BIT(CLOCKS_PER_BIT)) usb (
        .out_valid     (in_valid),
        .out_data      (in_data),
        .out_last      (in_last),
        .result_record ({6'd0, best_level[offer], 6'd0, best_level[bid],
                         7'd0, best_valid[offer], best_quantity[offer],
                         7'd0, best_valid[bid], best_quantity[bid],
                         result_delay, 5'd0, result_fault, result_outside, result_trusted,
                         6'd0, result_symbol, 8'hA5}),
        .summary       ({longest_delay, shortest_delay, repeats, missed, damaged, updates, messages, packets}),
        .*
    );

    market_core core (
        .rst         (core_reset),
        .id_write    (setting_write && setting_byte < 8),
        .id_address  ({setting_symbol, setting_byte[2:0]}),
        .id_data     (setting_data),
        .base_write  (setting_write && setting_byte == 11),
        .base_symbol (setting_symbol),
        .base_data   ({setting_data, base_start}),
        .*
    );

    screen_writer writer (.*);

    assign busy        = in_valid;
    assign all_trusted = &trusted;
    assign any_damaged = damaged != 0;

endmodule
