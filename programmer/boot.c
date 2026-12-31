// Pi 4 SPI0 via /dev/gpiomem. Report only aggregate counts.
#include <stdint.h>
#include <stdio.h>
#include <sys/mman.h>
#include <fcntl.h>
#include <unistd.h>
#include <string.h>
#include <time.h>
#include <stdlib.h>
#define CS (1u<<8)
#define CLK (1u<<11)
#define MOSI (1u<<10)
static volatile uint32_t *p;
static uint16_t word(uint16_t tx,int sending){
 unsigned rx=0;
 for(int j=15;j>=0;j--){
   if(sending) p[(tx>>(j^8))&1?7:10]=MOSI;
   (void)p[13];
   rx |= ((p[13]>>9)&1)<<(j^8);
   p[7]=CLK;
   (void)p[13];
   p[10]=CLK;
   (void)p[13];
 }
 return rx;
}
static void transfer(unsigned addr,int rd,uint16_t *v,int n){
 p[10]=CS; usleep(2);
 word((addr<<1)|rd,1);
 p[10]=MOSI;
 for(int i=0;i<n;i++) {
   if(rd) v[i]=word(0,0);
   else word(v[i],1);
 }
 p[7]=CS; usleep(2);
}

int main(void) {
    int fd=open("/dev/gpiomem",O_RDWR|O_SYNC);
    if(fd<0)return 1;
    p=mmap(NULL,4096,PROT_READ|PROT_WRITE,MAP_SHARED,fd,0);
    if(p==MAP_FAILED)return 2;
    const uint16_t expected[]={0xbad2,0x6032,10,1,1,3,186,3,15,177,0,1,0};
    uint16_t first=0;
    for(int i=0;i<3;i++){
        uint16_t cfg[13],s[9];
        transfer(0,1,cfg,13);
        transfer(0x5000,1,s,9);
        printf("Boot %04x%04x version %04x%04x BF %04x DB %04x AD %04x status %04x frame %u\n",
           cfg[1],cfg[0],cfg[3],cfg[2],s[0],s[6],s[8],s[1],s[2]);
        if(memcmp(cfg,expected,sizeof(expected)) || s[0]!=0xbf01 || s[6]!=0xdb01 || s[8]!=0xad01 || s[1]!=1)return 3;
        if(!i)first=s[2];
        if(i==2 && ((uint16_t)(s[2]-first)<2 || (uint16_t)(s[2]-first)>5))return 4;
        usleep(50000);
    }
    return 0;
}
