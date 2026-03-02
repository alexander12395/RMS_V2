-- top_ax7035.vhd
--
-- Top-level for Alinx AX7035 board.
-- Generates a simulated 50 Hz triangle wave (for testing), computes
-- sliding-window sum-of-squares, and streams both the raw sample
-- and sumsq over UART at 921600 baud.
--
-- When you connect a real ADC, replace the triangle wave generator
-- with your ADC interface and feed its output into x_in.

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity top_ax7035 is
  port (
    clk50    : in  std_logic;
    uart_rxd : in  std_logic;   -- unused for now, leave unconnected
    uart_txd : out std_logic
  );
end entity;

architecture rtl of top_ax7035 is

  signal rst : std_logic := '0';

  --------------------------------------------------------------------------
  -- 64 kHz sample enable via phase accumulator
  -- PHASE_INC = round(64000 / 50e6 * 2^32) = 5497558
  -- Actual rate = 5497558 * 50e6 / 2^32 ~= 64007 Hz (close enough)
  --------------------------------------------------------------------------
  signal sample_en : std_logic := '0';
  signal phase_acc : unsigned(31 downto 0) := (others => '0');
  constant PHASE_INC : unsigned(31 downto 0) := to_unsigned(5497558, 32);

  --------------------------------------------------------------------------
  -- Simulated 50 Hz triangle wave
  -- At ~64 kHz, one 50 Hz cycle = 1280 samples.
  -- sine_phase counts 0..1279 per cycle.
  -- Triangle: rise 0..320, fall 320..960, rise 960..1279
  -- Peak = 6291456 (~75 % of 2^23-1) to stay well within 24-bit range.
  -- Step per half-cycle (320 samples): 6291456 / 320 = 19661
  --------------------------------------------------------------------------
  signal sine_phase : unsigned(10 downto 0) := (others => '0'); -- 0..1279
  signal x_in       : signed(23 downto 0)   := (others => '0');

  --------------------------------------------------------------------------
  -- Sliding sum-of-squares
  --------------------------------------------------------------------------
  signal sumsq_out  : unsigned(63 downto 0);
  signal valid_full : std_logic;

  --------------------------------------------------------------------------
  -- UART + packetizer signals
  --------------------------------------------------------------------------
  signal tx_busy : std_logic;
  signal tx_send : std_logic;
  signal tx_data : std_logic_vector(7 downto 0);

begin

  --------------------------------------------------------------------------
  -- 64 kHz sample enable
  --------------------------------------------------------------------------
  process(clk50)
    variable acc_next : unsigned(31 downto 0);
  begin
    if rising_edge(clk50) then
      acc_next := phase_acc + PHASE_INC;
      if acc_next < phase_acc then   -- carry = overflow => pulse
        sample_en <= '1';
      else
        sample_en <= '0';
      end if;
      phase_acc <= acc_next;
    end if;
  end process;

  --------------------------------------------------------------------------
  -- Simulated 50 Hz triangle wave
  -- sine_phase counts 0..1279 (one full 50 Hz cycle at ~64 kHz)
  -- Quarter-period = 320 samples; step = PEAK/320 = 6291456/320 = 19661
  --------------------------------------------------------------------------
  process(clk50)
    variable half : integer;
    variable tri  : signed(23 downto 0);
  begin
    if rising_edge(clk50) then
      if sample_en = '1' then
        if sine_phase = 1279 then
          sine_phase <= (others => '0');
        else
          sine_phase <= sine_phase + 1;
        end if;

        half := to_integer(sine_phase);
        if half <= 320 then
          -- Rising flank: 0 -> +PEAK
          tri := to_signed(half * 19661, 24);
        elsif half <= 960 then
          -- Falling flank: +PEAK -> -PEAK
          tri := to_signed(6291456 - ((half - 320) * 19661), 24);
        else
          -- Rising flank: -PEAK -> 0
          tri := to_signed(-6291456 + ((half - 960) * 19661), 24);
        end if;
        x_in <= tri;
      end if;
    end if;
  end process;

  --------------------------------------------------------------------------
  -- Sliding sum-of-squares (N=1280 = one full 50 Hz cycle at ~64 kHz)
  --------------------------------------------------------------------------
  u_sumsq : entity work.sliding_sumsq
    generic map (
      N => 1280
    )
    port map (
      clk        => clk50,
      rst        => rst,
      sample_en  => sample_en,
      x_in       => x_in,
      sumsq_out  => sumsq_out,
      valid_full => valid_full
    );

  --------------------------------------------------------------------------
  -- Packetizer: decimates and frames data for UART
  -- DECIMATE=7 => ~9143 packets/s => 91430 bytes/s => needs ~915 kbaud
  -- 921600 baud provides sufficient headroom.
  --------------------------------------------------------------------------
  u_pkt : entity work.uart_packetizer
    generic map (
      DECIMATE => 7
    )
    port map (
      clk        => clk50,
      rst        => rst,
      sample_en  => sample_en,
      x_in       => x_in,
      sumsq_in   => sumsq_out,
      valid_full => valid_full,
      tx_busy    => tx_busy,
      tx_send    => tx_send,
      tx_data    => tx_data
    );

  --------------------------------------------------------------------------
  -- UART TX: 921600 baud, 8N1
  -- CLKS_PER_BIT = 50000000 / 921600 = 54  (0.46% error, acceptable)
  --------------------------------------------------------------------------
  u_uart : entity work.uart_tx_8n1
    generic map (
      CLK_HZ => 50000000,
      BAUD   => 921600
    )
    port map (
      clk     => clk50,
      rst     => rst,
      send    => tx_send,
      data_in => tx_data,
      busy    => tx_busy,
      tx      => uart_txd
    );

end architecture;
