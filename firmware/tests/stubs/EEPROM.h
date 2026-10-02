#pragma once
#include <cstdint>
#include <cstring>
struct EEPROMClass { uint8_t mem[512]; EEPROMClass(){memset(mem,0xFF,sizeof mem);} uint8_t read(int a){return mem[a];} void write(int a,uint8_t v){mem[a]=v;} bool commit(){return true;} };
static EEPROMClass EEPROM;
