               Slot 0 (BIOS)     Slot 1 (Your 32KB Cart)    Slot 3 (64KB RAM)
             +---------------+   +---------------------+   +------------------+
    $0000    | MSX BIOS ROM  |   |       (empty)       |   |  RAM (hidden)    |  Page 0
    $4000    | MSX BASIC ROM |   | ZEXAR lower 16 KB   |   |  RAM (hidden)    |  Page 1
    $8000    |   (empty)     |   | ZEXAR upper 16 KB   |   |  RAM             |  Page 2
    $C000    |   (empty)     |   |       (empty)       |   |  User RAM + BIOS |  Page 3
             +---------------+   +---------------------+   +------------------+

the MSX "AB" cartridge header has no ROM size field!

  Look at src/rom.asm:10-14:

      defb "AB"
      defw main
      defw 0, 0, 0
      defw 0, 0, 0

  The BIOS has no way to tell whether the cartridge at $4000 is a 16 KB ROM (which only  
  occupies $4000–$7FFF and may expect RAM at $8000–$BFFF, like a BASIC extension or Disk ROM)  
  or a 32 KB ROM (which spans $4000–$BFFF).

  So during boot, the MSX BIOS plays it safe:

  1. It maps RAM into Page 2 ($8000–$BFFF) and Page 3 ($C000–$FFFF).
  2. It scans Page 1 ($4000) for "AB" headers and maps only Page 1 to your cartridge before
  calling main.
  3. Any cartridge larger than 16 KB is expected to map Page 2 to its own slot itself via 
  ENASLT.


