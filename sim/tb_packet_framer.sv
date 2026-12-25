// Sends packets.txt to packet_framer and checks what it says about every byte.
`timescale 1ns / 1ps

module tb_packet_framer;

    logic        clk = 0, rst = 1;
    logic        in_valid = 0, in_last = 0;
    logic [7:0]  in_data = 0;
    logic [1:0]  section;
    logic [15:0] offset, template_id;
    logic        message_end, bad_packet;

    packet_framer dut (.*);

    always #5 clk = ~clk;

    localparam int MAX_TESTS = 16;
    localparam int SHOWN = 5;           // mistakes printed for each test
    string names [MAX_TESTS];
    string section_names [4] = '{"PACKET_HEADER", "MESSAGE_HEADER", "BODY", "SKIP"};
    int    mistakes [MAX_TESTS];
    int    number_of_tests = 0, checked = 0;

    int          test, packet, position;
    logic        last, bad;
    logic [7:0]  data;
    logic [1:0]  want_section;
    logic [15:0] want_offset, want_template;

    task automatic mistake(string text);
        mistakes[test]++;
        if (mistakes[test] <= SHOWN)
            $display("  test %0d, packet %0d, byte %0d, time %0d ns: %s",
                     test + 1, packet + 1, position, $time, text);
    endtask

    // speed 0: a byte on every clock. speed 1: random pauses between bytes.
    task automatic play(int speed);
        int file, previous;
        file = $fopen("packets.txt", "r");
        if (file == 0) $fatal(1, "packets.txt is missing");
        previous = -1; packet = 0; position = 0;

        while ($fscanf(file, "%h %h %h %h %h %h %h", test, last, data, want_section,
                       want_offset, want_template, bad) == 7) begin
            if (test != previous) begin packet = 0; position = 0; previous = test; end

            while (speed == 1 && $urandom_range(3) == 0) begin
                in_valid = 0; in_last = $urandom; in_data = $urandom;
                @(posedge clk); #1;
                if (bad_packet !== 0) mistake("bad_packet is 1 during a pause");
            end

            in_valid = 1; in_data = data; in_last = last;
            #7;
            checked++;
            if (section !== want_section)
                mistake($sformatf("section is %s, should be %s",
                        $isunknown(section) ? "unknown" : section_names[section], section_names[want_section]));
            else if (want_section != 3 && offset !== want_offset)
                mistake($sformatf("offset is %0d, should be %0d", offset, want_offset));
            else if (want_section == 2 && template_id !== want_template)
                mistake($sformatf("template_id is %0d, should be %0d", template_id, want_template));

            @(posedge clk); #1;
            if (bad_packet !== bad)
                mistake($sformatf("bad_packet is %b after this byte, should be %b", bad_packet, bad));

            position++;
            if (last) begin position = 0; packet++; end
        end
        $fclose(file);
        in_valid = 0; in_last = 0;
    endtask

    initial begin
        int file, failed;
        file = $fopen("test_names.txt", "r");
        if (file == 0) $fatal(1, "test_names.txt is missing");
        while ($fgets(names[number_of_tests], file)) begin
            names[number_of_tests] = names[number_of_tests].substr(0, names[number_of_tests].len() - 2);
            number_of_tests++;
        end
        $fclose(file);

        repeat (3) @(posedge clk);
        #1 rst = 0;
        play(0);
        repeat (3) @(posedge clk);
        #1;
        play(1);

        $display("");
        failed = 0;
        for (int i = 0; i < number_of_tests; i++) begin
            $display("%s  %0d. %s%s", mistakes[i] == 0 ? "PASS" : "FAIL", i + 1, names[i],
                     mistakes[i] == 0 ? "" : $sformatf("  (%0d mistakes)", mistakes[i]));
            if (mistakes[i] != 0) failed++;
        end
        if (checked == 0 || number_of_tests == 0) $display("RESULT: FAIL, nothing was checked");
        else if (failed == 0) $display("RESULT: PASS, %0d bytes checked", checked);
        else $display("RESULT: FAIL, %0d of %0d tests", failed, number_of_tests);
        $finish;
    end
endmodule
