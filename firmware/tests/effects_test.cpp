#include <cstdio>
#include <cstring>
#include "stubs/fastled_mock.h"
struct ModeType { uint8_t Brightness=50,Speed=225,Scale=40; };
static ModeType modes[100]; static uint8_t currentMode=0; static bool loadingFlag=true;
static CRGB leds[NUM_LEDS];
static inline uint16_t XY(uint8_t x,uint8_t y){ return y*WIDTH+x; }
static void dimAll(uint8_t v){ for(int i=0;i<(int)NUM_LEDS;i++){ leds[i].r=leds[i].r*v/256; leds[i].g=leds[i].g*v/256; leds[i].b=leds[i].b*v/256; } }
#include "build/types_soft.h"
// effectsSoft.ino с подменой инициализации палитры
#define static_pal_hack
#include "build/effects_soft_copy.cpp"
int main(){
  const char*names[]={"breathing","candle","sunset","fireworks","galaxy","jellyfish"};
  void(*fn[])()={breathingRoutine,candleRoutine,sunsetRoutine,softFireworksRoutine,galaxyRoutine,jellyfishRoutine};
  uint8_t scales[]={8,50,40,50,60,75};
  FILE*f=fopen("build/frames.ppm","wb"); int cols=8, rows=6, S=16, scale=6;
  int W=cols*S*scale+ (cols+1)*4, H=rows*S*scale+(rows+1)*4;
  static uint8_t img[2000*2000*3]; memset(img,20,sizeof img);
  for(int e=0;e<6;e++){
    currentMode=e; modes[e].Scale=scales[e]; loadingFlag=true; memset(leds,0,sizeof leds);
    int total=0; double sum=0; bool bad=false;
    for(int fr=0; fr<400; fr++){
      fn[e]();
      if(fr%50==49 && fr/50<8){ int c=fr/50;
        for(int y=0;y<16;y++)for(int x=0;x<16;x++){ CRGB p=leds[XY(x,y)];
          for(int dy=0;dy<scale;dy++)for(int dx=0;dx<scale;dx++){ int px=4+c*(S*scale+4)+x*scale+dx, py=4+e*(S*scale+4)+y*scale+dy; uint8_t*o=img+(py*W+px)*3; o[0]=p.r;o[1]=p.g;o[2]=p.b; } } }
      for(int i=0;i<(int)NUM_LEDS;i++){ sum+=leds[i].r+leds[i].g+leds[i].b; total++; }
    }
    printf("%-10s средняя яркость %.1f\n",names[e],sum/total/3);
  }
  fprintf(f,"P6\n%d %d\n255\n",W,H); fwrite(img,1,W*H*3,f); fclose(f); return 0; }
