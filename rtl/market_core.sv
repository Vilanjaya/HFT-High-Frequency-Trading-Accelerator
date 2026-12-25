// Packet bytes in, best prices out.
// Accepts one byte on every clock and never asks the sender to wait.
module market_core (
    input  logic        clk,
    input  logic        rst,

    input  logic        in_valid,
    input  logic [7:0]  in_data,
    input  logic        in_last,

    input  logic        id_write,
    input  logic [4:0]  id_address,
    input  logic [7:0]  id_data,
    input  logic        base_write,
    input  logic [1:0]  base_symbol,
    input  logic [31:0] base_data,

    // One result for every message about one of the four symbols
    output logic        result_valid,
    output logic [1:0]  result_symbol,
    output logic        result_trusted,
    output logic        result_outside,
    output logic        result_fault,
    output logic [7:0]  result_delay,       // clocks since the last byte of the message

    output logic [3:0]  trusted,
    output logic [7:0]  best_valid,
    output logic [9:0]  best_level    [8],
    output logic [23:0] best_quantity [8],

    input  logic        view_request,
    input  logic [12:0] view_address,
    output logic        view_done,
    output logic [23:0] view_quantity,

    output logic [23:0] packets,
    output logic [23:0] messages,
    output logic [23:0] updates,
    output logic [23:0] damaged,
    output logic [23:0] missed,
    output logic [23:0] repeats,
    output logic [7:0]  shortest_delay,
    output logic [7:0]  longest_delay
);

    logic [1:0]  section;
    logic [15:0] offset, template_id;
    logic        message_end, bad_packet;
    logic        drop, repeated_now, missed_now;
    logic        order_valid, order_side, order_priced, clear_bids, clear_offers, order_fault, too_short, price_ready;
    logic [1:0]  order_symbol;
    logic [31:0] order_price;
    logic signed [24:0] order_change;
    logic        distrust_all;

    assign distrust_all = missed_now || too_short || (bad_packet && !drop);

    packet_framer framer (.*);

    sequence_check sequence_check (
        .in_header (section == 2'd0),
        .offset    (offset[3:0]),
        .repeated  (repeated_now),
        .missed    (missed_now),
        .*
    );

    message_decoder decoder (
        .in_body (section == 2'd2),
        .*
    );

    order_book book (.*);

    logic [7:0] age;
    assign result_delay = age;

    always_ff @(posedge clk) begin
        if (message_end)      age <= 8'd1;
        else if (age != 8'hFF) age <= age + 8'd1;

        if (rst) begin
            packets        <= 24'd0;
            messages       <= 24'd0;
            updates        <= 24'd0;
            damaged        <= 24'd0;
            missed         <= 24'd0;
            repeats        <= 24'd0;
            shortest_delay <= 8'hFF;
            longest_delay  <= 8'd0;
        end else begin
            if (in_valid && in_last)     packets  <= packets + 24'd1;
            if (message_end && !drop)    messages <= messages + 24'd1;
            if (bad_packet || too_short) damaged  <= damaged + 24'd1;
            if (missed_now)              missed   <= missed + 24'd1;
            if (repeated_now)            repeats  <= repeats + 24'd1;
            if (result_valid) begin
                updates <= updates + 24'd1;
                if (age < shortest_delay) shortest_delay <= age;
                if (age > longest_delay)  longest_delay  <= age;
            end
        end
    end

endmodule
