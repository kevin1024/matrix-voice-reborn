// MATRIX Voice Pi 4 only. BCM GPIO, one 6-bit JTAG TAP.
// USER1 framing per MATRIX xc3sprog progalgspiflash.cpp. SPI MSB first.
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mman.h>
#include <fcntl.h>
#include <unistd.h>
#ifndef SIM
#define TCK (1u<<27)
#define TMS (1u<<17)
#define TDI (1u<<23)
#define TDO (1u<<22)
static volatile uint32_t *gpio;
static unsigned tick(int ms,int di) {
    unsigned hi=(ms?TMS:0)|(di?TDI:0);
    gpio[10]=TCK;
    gpio[10]=(TMS|TDI)&~hi;
    gpio[7]=hi;
    unsigned r=!!(gpio[13]&TDO);
    gpio[7]=TCK;
    (void)gpio[13];
    return r;
}
static void reset_tap(void) {
    for(int i=0;i<7;i++) tick(1,1);
    tick(0,1);
}
static void start(int ir) {
    tick(1,0);
    if(ir) tick(1,0);
    tick(0,0); tick(0,0);
}
static void end(void) {tick(1,0); tick(0,0);}
static unsigned scan(int ir,unsigned v,int n) {
    start(ir);
    unsigned r=0;
    for(int i=0;i<n;i++) r|=tick(i==n-1,(v>>i)&1)<<i;
    end();
    return r;
}
static uint8_t shift(uint8_t v,int last) {
    uint8_t r=0;
    for(int i=7;i>=0;i--) r=(r<<1)|tick(last&&i==0,(v>>i)&1);
    return r;
}
static void read_spi(int id,unsigned addr,uint8_t *buf,int count) {
    int skip=id?1:4, bits=(count+skip)*8;
    uint8_t header[]={0x59,0xa6,0x59,0xa6,bits>>8,bits,id?0x9f:0x03,addr>>16,addr>>8,addr};
    scan(1,2,6);
    start(0);
    for(int i=0;i<6+skip;i++) shift(header[i],0);
    for(int i=0;i<count;i++) shift(0,i==count-1);
    end();
    scan(1,2,6);
    start(0);
    for(int i=0;i<skip;i++) shift(0,0);
    for(int i=0;i<count;i++) buf[i]=shift(0,i==count-1);
    end();
}
static int dump_main(int argc,char **argv) {
    int fd=open("/dev/gpiomem",O_RDWR|O_SYNC);
    if(fd<0) return 1;
    gpio=mmap(NULL,4096,PROT_READ|PROT_WRITE,MAP_SHARED,fd,0);
    if(gpio==MAP_FAILED) return 1;
    reset_tap();
    unsigned id=scan(0,0,32),ir=scan(1,0x3f,6);
    printf("IDCODE %08x IR %02x\n",id,ir); fflush(stdout);
    if((id&0x0fffffff)!=0x04001093 || (ir&0x33)!=0x31) return 2;
    if(argc==1) return 0;
    if(argc!=2 || strcmp(argv[1],"bridge")) return 3;
    uint8_t chip[4],check[4],data[1024];
    read_spi(1,0,chip,4);
    read_spi(1,0,chip,4);
    read_spi(1,0,check,4);
    printf("JEDEC %02x %02x %02x %02x\n",chip[0],chip[1],chip[2],chip[3]); fflush(stdout);
    if(memcmp(check,chip,4) || memcmp(chip,"\xc2\x20\x17\xc2",4)) return 4;
    unsigned size=1u<<chip[2];
    for(int pass=1;pass<=2;pass++) {
        FILE *f=fopen(pass==1?"first.bin":"second.bin","wbx");
        if(!f) return 5;
        unsigned chunk=pass==1?1024:512;
        for(unsigned a=0;a<size;a+=chunk) {
            read_spi(0,a,data,chunk);
            if(fwrite(data,1,chunk,f)!=chunk) return 6;
        }
        if(fflush(f)||fsync(fileno(f))||fclose(f)) return 7;
        printf("Pass %d complete, %u bytes\n",pass,size); fflush(stdout);
    }
    reset_tap();
    return 0;
}
#endif
enum { SIZE=8388608, BLOCK=65536, PAGE=256, LIMIT=6*BLOCK };
static uint8_t stock[SIZE], target[SIZE], actual[SIZE];
#ifdef SIM
static uint8_t *sim;
static int erases, programs, fail_at;
static void readback(unsigned a, unsigned n) { memcpy(actual+a,sim+a,n); }
static int write_op(unsigned a,const uint8_t *data) {
    if(a>=LIMIT || a%(data?PAGE:BLOCK)) abort();
    if(!data) { memset(sim+a,255,BLOCK); erases++; }
    else {
        if(++programs==fail_at) return 1;
        for(int i=0;i<PAGE;i++) sim[a+i]&=data[i];
    }
    return 0;
}
#else
static void readback(unsigned a,unsigned n) {
    for(unsigned i=a;i<a+n;i+=1024) read_spi(0,i,actual+i,1024);
}
static void command(uint8_t op,unsigned a,const uint8_t *data,int n) {
    unsigned bits=8*n;
    uint8_t buf[]={0x59,0xa6,0x59,0xa6,bits>>8,bits,op,a>>16,a>>8,a};
    scan(1,2,6);
    start(0);
    for(int i=0;i<n+6;i++) shift(i<10?buf[i]:data[i-10],i==n+5);
    end();
}
static int status(void) {
    command(5,0,NULL,2);
    scan(1,2,6);
    start(0); shift(0,0); int s=shift(0,1); end();
    return s;
}
static int ready(void) {
    for(int i=0;i<5000;i++) {
        int s=status();
        if(!(s&1)) return s;
        usleep(1000);
    }
    return -1;
}
static int write_op(unsigned a,const uint8_t *data) {
    if(a>=LIMIT || a%(data?PAGE:BLOCK) || status()!=0) return 1;
    command(6,0,NULL,1);
    if(status()!=2) return 2;
    command(data?0x02:0xd8,a,data,data?4+PAGE:4);
    return ready()!=0;
}
static int identify(void) {
    if(dump_main(1,NULL)) return 1;
    uint8_t id[4];
    for(int i=0;i<3;i++){
        read_spi(1,0,id,4);
        if(i && memcmp(id,"\xc2\x20\x17\xc2",4)) return 2;
    }
    int s=ready();
    printf("MX25L c22017 status %d\n",s);
    if(s!=0) return 3;
    command(6,0,NULL,1);
    int enabled=status();
    command(4,0,NULL,1);
    return enabled!=2 || status()!=0;
}
#endif
static int update(const uint8_t *want) {
    // Keep sector zero intact until the other sectors verify.
    for(int a=LIMIT-BLOCK;a>=0;a-=BLOCK){
        if(!memcmp(actual+a,want+a,BLOCK)) continue;
        printf("Replacing block %06x\n",a);
        if(write_op(a,NULL)) return 11;
        readback(a,BLOCK);
        for(int i=a;i<a+BLOCK;i++) if(actual[i]!=255) return 12;
        for(int i=a;i<a+BLOCK;i+=PAGE)
            if(memcmp(actual+i,want+i,PAGE) && write_op(i,want+i)) return 13;
        readback(a,BLOCK);
        if(memcmp(actual+a,want+a,BLOCK)) return 14;
    }
    readback(0,SIZE);
    if(memcmp(actual,want,SIZE)) return 15;
    puts("All 8388608 bytes verified");
    return 0;
}
static void load(const char *path,uint8_t *out) {
    FILE *f=fopen(path,"rb");
    if(!f || fread(out,1,SIZE,f)!=SIZE || fgetc(f)!=EOF || fclose(f)) exit(3);
}
int main(int argc,char **argv) {
    setbuf(stdout,NULL);
    if(argc<2) return 2;
    int restore=!strcmp(argv[1],"restore");
    int dump=!strcmp(argv[1],"backup");
    if(dump ? argc!=2 : (argc!=3 || strcmp(argv[2],"--write"))) return 2;
    if(!restore && !dump && strcmp(argv[1],"install")) return 2;
#ifdef SIM
    int device=open("sim.bin",O_RDWR);
    if(device<0 || lseek(device,0,SEEK_END)!=SIZE) return 3;
    sim=mmap(NULL,SIZE,PROT_READ|PROT_WRITE,MAP_SHARED,device,0);
    if(sim==MAP_FAILED) return 3;
    if(getenv("FAIL_PAGE") && !restore) fail_at=atoi(getenv("FAIL_PAGE"));
    if(dump) {
        for(int n=0;n<2;n++){
            FILE *f=fopen(n?"second.bin":"first.bin","wbx");
            if(!f || fwrite(sim,1,SIZE,f)!=SIZE || fclose(f)) return 4;
        }
        return 0;
    }
#else
    if(dump) return dump_main(2,(char *[]){"flash","bridge"});
    if(identify()) return 5;
#endif
    load("stock.bin",stock);
    readback(0,SIZE);
    if(memcmp(actual+LIMIT,stock+LIMIT,SIZE-LIMIT)) return 6;
    if(restore) return update(stock);
    load("target.bin",target);
    if(memcmp(stock+LIMIT,target+LIMIT,SIZE-LIMIT) || !memcmp(stock,target,LIMIT)) return 4;
    if(memcmp(actual,stock,SIZE)) return 7;
    puts("Full stock image matched");
    int fd=open("started",O_WRONLY|O_CREAT|O_EXCL,0600);
    if(fd<0 || fsync(fd) || close(fd)) return 9;
    return update(target);
}
