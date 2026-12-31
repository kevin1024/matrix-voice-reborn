// Raspberry Pi 4, SPI0 CE0, mode 0. Read only the first four words.
#include <stdint.h>
#include <stdio.h>
#include <sys/mman.h>
#include <fcntl.h>
#include <unistd.h>
int main(void) {
 int fd=open("/dev/gpiomem",O_RDWR|O_SYNC);
 if(fd<0) return 1;
 volatile uint32_t *p=mmap(NULL,4096,PROT_READ|PROT_WRITE,MAP_SHARED,fd,0);
 if(p==MAP_FAILED) return 1;
 uint8_t rx[10]={0};
 p[10]=1<<8;
 for(int i=0;i<80;i++) {
   p[i==7?7:10]=1<<10;
   usleep(2);
   rx[i/8]=(rx[i/8]<<1)|((p[13]>>9)&1);
   p[7]=1<<11;
   usleep(2);
   p[10]=1<<11;
 }
 p[7]=1<<8;
 for(int i=2;i<10;i++) printf("%02x ",rx[i]);
 puts("");
 return 0;
}
