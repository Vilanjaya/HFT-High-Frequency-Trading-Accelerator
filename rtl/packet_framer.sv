// Finds the headers and messages in a stream of packet bytes.
module packet_framer (
    input  logic        clk,
    input  logic        rst,

    input  logic        in_valid,
    input  logic [7:0]  in_data,
    input  logic        in_last,        // last byte of the packet

    // These describe the byte on in_data
    output logic [1:0]  section,
    output logic [15:0] offset,         // position in the section, from 0
    output logic [15:0] template_id,    // message type, correct during BODY
    output logic        message_end,    // last byte of a message

    output logic        bad_packet      // one clock after the byte that shows damage
);

    localparam logic [1:0] PACKET_HEADER  = 2'd0;
    localparam logic [1:0] MESSAGE_HEADER = 2'd1;
    localparam logic [1:0] BODY           = 2'd2;
    localparam logic [1:0] SKIP           = 2'd3;   // rest of a damaged packet

    localparam logic [15:0] ENCODING = 16'hEB50;

    logic [15:0] message_length;
    logic [15:0] body_length;
    logic        no_body, last_of_body;     // worked out one byte early
    logic [7:0]  encoding_low;
    logic        damaged;

    always_comb begin
        message_end = 1'b0;
        damaged     = 1'b0;

        if (in_valid) begin
            if (section == MESSAGE_HEADER)
                message_end = offset == 16'd11 && no_body;
            else if (section == BODY)
                message_end = last_of_body;

            if (section == MESSAGE_HEADER && offset == 16'd3)
                damaged = {in_data, encoding_low} != ENCODING || message_length < 16'd12;
            if (in_last && section != SKIP && !message_end)
                damaged = 1'b1;
        end
    end

    always_ff @(posedge clk) begin
        bad_packet <= damaged && !rst;

        if (rst) begin
            section <= PACKET_HEADER;
            offset  <= 16'd0;
        end else if (in_valid) begin
            offset <= offset + 16'd1;

            if (section == MESSAGE_HEADER) begin
                case (offset)
                    16'd0: message_length[7:0]  <= in_data;
                    16'd1: message_length[15:8] <= in_data;
                    16'd2: encoding_low         <= in_data;
                    16'd4: body_length          <= message_length - 16'd12;
                    16'd5: no_body              <= body_length == 16'd0;
                    16'd6: template_id[7:0]     <= in_data;
                    16'd7: template_id[15:8]    <= in_data;
                    default: ;
                endcase
            end

            if (section == MESSAGE_HEADER) last_of_body <= body_length == 16'd1;
            else                           last_of_body <= offset + 16'd2 == body_length;

            if (in_last) begin
                section <= PACKET_HEADER;
                offset  <= 16'd0;
            end else if (damaged) begin
                section <= SKIP;
            end else if (message_end || (section == PACKET_HEADER && offset == 16'd15)) begin
                section <= MESSAGE_HEADER;
                offset  <= 16'd0;
            end else if (section == MESSAGE_HEADER && offset == 16'd11) begin
                section <= BODY;
                offset  <= 16'd0;
            end
        end
    end

endmodule
