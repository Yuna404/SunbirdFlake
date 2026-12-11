#!/usr/bin/env python3

from memory import counters, mapping_rows, uss


def test_smaps():
    data = [
        "800000-900000 r-xp 00000000 00:01 1 /fixture/profile/discord-phoenix\n",
        "Pss:                 80 kB\n",
        "Private_Dirty:        5 kB\n",
        "Private_Clean:       70 kB\n",
        "FilePmdMapped:       64 kB\n",
        "900000-a00000 rw-s 00000000 00:02 2 /dev/nvidiactl\n",
        "Pss:                 20 kB\n",
        "a00000-b00000 r--p 00000000 00:01 3 /fixture/profile/libphoenix.so (deleted)\n",
        "Pss:                 11 kB\n",
    ]
    phoenix, gpu, sunbird = mapping_rows(data)
    assert phoenix == {
        "name": "discord-phoenix", "perms": "r-xp", "group": "Phoenix", "Pss": 80,
        "Private_Dirty": 5, "Private_Clean": 70, "FilePmdMapped": 64,
    }
    assert uss(phoenix) == 75
    assert gpu["group"] == "NVIDIA" and gpu["Pss"] == 20
    assert sunbird["group"] == "Sunbird" and sunbird["name"] == "libphoenix.so"
    assert counters(["Pss_File: 107 kB\n", "Anonymous: 15 kB\n"]) == {"Pss_File": 107}


test_smaps()
