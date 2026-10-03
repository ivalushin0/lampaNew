#include <cstdio>
#include <cstdlib>
#include <string>
#include <openssl/sha.h>
static uint32_t now=1000; static uint32_t millis(){return now;}
static uint32_t rnd=0x1234567; 
#define RANDOM_REG32 (rnd=rnd*1664525u+1013904223u)
#include "../gunner47_v2.87in1/AuthManager.h"
static std::string hex(const unsigned char*d,int n){char b[3];std::string s;for(int i=0;i<n;i++){snprintf(b,3,"%02x",d[i]);s+=b;}return s;}
static std::string sha(const std::string&m){unsigned char o[32];SHA256((const unsigned char*)m.data(),m.size(),o);return hex(o,32);}
static int fails=0;
#define CHECK(c) do{ if(!(c)){printf("FAIL line %d: %s\n",__LINE__,#c);fails++;} }while(0)
static std::string cmd(const std::string&c,uint32_t ip,bool*pass=nullptr){char r[255]="";auto res=lampAuth.handle(c.c_str(),r,ip);if(pass)*pass=(res==AuthManager::PASS);return r;}
int main(){
  lampAuth.init(100);
  bool p;
  CHECK(cmd("AUTH_REQ",1)=="AUTH_OPEN");
  cmd("EFF 5",1,&p); CHECK(p);                       // без пароля всё открыто
  std::string K=sha("GyverLamp:secret"), K2=sha("GyverLamp:new");
  CHECK(cmd("PWD_SET zz",1)=="PWD_BAD");
  CHECK(cmd("PWD_SET "+K,1)=="PWD_OK");
  cmd("EFF 5",1,&p); CHECK(p);                       // установивший остался авторизован
  cmd("EFF 5",2,&p); CHECK(!p);
  CHECK(cmd("EFF 5",2)=="AUTH_REQUIRED");
  cmd("DISCOVER",2,&p); CHECK(p);
  CHECK(cmd("PWD_SET "+K2,2)=="AUTH_REQUIRED");      // чужой не может сменить пароль
  // успешный вход
  std::string r=cmd("AUTH_REQ",2); CHECK(r.rfind("AUTH_NONCE ",0)==0); std::string nonce=r.substr(11); CHECK(nonce.size()==32);
  CHECK(cmd("AUTH "+sha(nonce+K),2)=="AUTH_OK");
  cmd("EFF 5",2,&p); CHECK(p);
  CHECK(cmd("AUTH "+sha(nonce+K),3)=="AUTH_FAIL");   // nonce одноразовый, повтор не проходит
  cmd("EFF 5",3,&p); CHECK(!p);
  // неверный пароль и блокировка
  for(int i=0;i<3;i++){ nonce=cmd("AUTH_REQ",3).substr(11); CHECK(cmd("AUTH "+sha(nonce+K2),3)=="AUTH_FAIL"); }
  nonce=cmd("AUTH_REQ",3).substr(11); r=cmd("AUTH "+sha(nonce+K2),3); CHECK(r.rfind("AUTH_LOCKED",0)==0);
  CHECK(cmd("AUTH_REQ",3).rfind("AUTH_LOCKED",0)==0);
  now+=61000; CHECK(cmd("AUTH_REQ",3).rfind("AUTH_NONCE",0)==0);
  // смена пароля авторизованным, сохранение в EEPROM, новая загрузка
  CHECK(cmd("PWD_SET "+K2,2)=="PWD_OK");
  lampAuth.init(100); CHECK(lampAuth.isEnabled());
  cmd("EFF 5",2,&p); CHECK(!p);                      // после перезагрузки сессии сброшены
  nonce=cmd("AUTH_REQ",2).substr(11); CHECK(cmd("AUTH "+sha(nonce+K2),2)=="AUTH_OK");
  nonce=cmd("AUTH_REQ",4).substr(11); CHECK(cmd("AUTH "+sha(nonce+K),4)=="AUTH_FAIL"); // старый пароль не работает
  // таймаут сессии
  now+=601000; cmd("EFF 5",2,&p); CHECK(!p);
  // снятие пароля
  nonce=cmd("AUTH_REQ",2).substr(11); cmd("AUTH "+sha(nonce+K2),2);
  CHECK(cmd("PWD_CLEAR",2)=="PWD_OK"); CHECK(cmd("AUTH_REQ",9)=="AUTH_OPEN");
  CHECK(cmd("PWD_SET "+K,2)=="PWD_OK"); CHECK(cmd("AUTH_REQ",9).rfind("AUTH_NONCE",0)==0);
  lampAuth.reset(); CHECK(cmd("AUTH_REQ",9)=="AUTH_OPEN"); lampAuth.init(100); CHECK(!lampAuth.isEnabled());   // сброс кнопкой переживает перезагрузку
  printf(fails?"%d FAILED\n":"all ok\n",fails); return fails;
}
