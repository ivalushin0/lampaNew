// минимальная имитация FastLED для проверки effectsSoft.ino на компьютере
#pragma once
#include <cstdint>
#include <cmath>
#include <cstdlib>
#include <algorithm>
#define WIDTH 16U
#define HEIGHT 16U
#define NUM_LEDS (WIDTH*HEIGHT)
#define PROGMEM
struct CHSV { uint8_t h,s,v; CHSV(uint8_t H,uint8_t S,uint8_t V):h(H),s(S),v(V){} };
struct CRGB { uint8_t r=0,g=0,b=0; CRGB(){} CRGB(uint8_t R,uint8_t G,uint8_t B):r(R),g(G),b(B){}
  CRGB(uint32_t c):r(c>>16),g(c>>8),b(c){}
  CRGB(const CHSV&c){ float h=c.h/255.0f*6, s=c.s/255.0f, v=c.v/255.0f; int i=(int)h%6; float f=h-(int)h;
    float p=v*(1-s), q=v*(1-f*s), t=v*(1-(1-f)*s); float R,G,B;
    switch(i){case 0:R=v;G=t;B=p;break;case 1:R=q;G=v;B=p;break;case 2:R=p;G=v;B=t;break;case 3:R=p;G=q;B=v;break;case 4:R=t;G=p;B=v;break;default:R=v;G=p;B=q;}
    r=R*255;g=G*255;b=B*255; }
  CRGB& operator+=(const CRGB&o){ r=std::min(255,r+o.r); g=std::min(255,g+o.g); b=std::min(255,b+o.b); return *this; }
  CRGB& nscale8_video(uint8_t s){ r=r*s/256; g=g*s/256; b=b*s/256; return *this; }
  static const uint32_t Black=0, White=0xFFFFFF; };
struct CRGBPalette16 { CRGB c[256]; CRGBPalette16(){} };
typedef const uint8_t TGp[];
static inline uint8_t sin8(uint8_t t){ return (uint8_t)(127.5f+127.5f*sinf(t*6.2832f/256)); }
static inline uint8_t inoise8(uint16_t x,uint16_t y=0,uint16_t z=0){ return (uint8_t)(127.5f+127.5f*sinf(x*0.021f)*cosf(y*0.017f+z*0.013f)); }
static inline uint8_t random8(){ return rand()&255; }
static inline uint8_t random8(uint8_t n){ return rand()%n; }
static inline uint16_t random16(){ return rand()&0xFFFF; }
static inline void fill_solid(CRGB*l,int n,const CRGB&c){ for(int i=0;i<n;i++) l[i]=c; }
template<class T> static T constrain_(T a,T lo,T hi){ return a<lo?lo:(a>hi?hi:a); }
#define constrain(a,lo,hi) constrain_<int>((a),(lo),(hi))
#define DEFINE_GRADIENT_PALETTE(n) static const uint8_t n[] =
// палитра заката из effectsSoft.ino: линейная интерполяция по опорным точкам
static inline CRGBPalette16 makePal(const uint8_t*g){ CRGBPalette16 p; int k=0; for(int i=0;i<256;i++){ while(g[(k+1)*4]<i && g[(k+1)*4]!=255) k++; const uint8_t*a=g+k*4,*b=g+(k+1)*4; float t=b[0]==a[0]?0:(float)(i-a[0])/(b[0]-a[0]); t=std::min(1.0f,std::max(0.0f,t)); p.c[i]=CRGB(a[1]+(b[1]-a[1])*t,a[2]+(b[2]-a[2])*t,a[3]+(b[3]-a[3])*t);} return p; }
#define softSunsetPalette_INIT makePal(softSunsetGp)
static inline CRGB ColorFromPalette(const CRGBPalette16&p,uint8_t i){ return p.c[i]; }
