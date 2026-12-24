// Offline Ito adapter for KOReader. GPL-3.0-or-later.
#include "itofs.h"
#include "sonic.h"
#include "ito_frontend.h"
#include <cstdio>
#include <cstdlib>
#include <cstdint>
#include <cstring>
#include <cmath>
#include <cerrno>
#include <csignal>
#include <string>
#include <vector>
#include <fstream>
#include <iterator>
#include <chrono>
#include <poll.h>
#include <sys/socket.h>
#include <sys/un.h>
#include <sys/stat.h>
#include <sys/file.h>
#include <fcntl.h>
#include <unistd.h>
static volatile sig_atomic_t running=1;
static void stop_server(int){running=0;}
static bool number(const char *s,double lo,double hi,double &v){char *e;errno=0;v=strtod(s,&e);return e!=s&&!*e&&!errno&&std::isfinite(v)&&v>=lo&&v<=hi;}
static void le16(FILE*f,uint16_t n){fputc(n&255,f);fputc(n>>8,f);}
static void le32(FILE*f,uint32_t n){le16(f,n&65535);le16(f,n>>16);}
static void header(FILE*f,uint32_t rate,uint32_t frames){fseek(f,0,SEEK_SET);fwrite("RIFF",1,4,f);le32(f,frames*2+36);fwrite("WAVEfmt ",1,8,f);le32(f,16);le16(f,1);le16(f,1);le32(f,rate);le32(f,rate*2);le16(f,2);le16(f,16);fwrite("data",1,4,f);le32(f,frames*2);}
struct Ito {
    itofs_model_t model={}; itofs_ctx_t context={};
    void *blob=nullptr,*hot=nullptr,*bulk=nullptr;
    ~Ito(){free(blob);free(hot);free(bulk);}
    bool load(const std::string &path){
        FILE*f=fopen(path.c_str(),"rb");if(!f)return false;
        fseek(f,0,SEEK_END);long size=ftell(f);rewind(f);
        bool ok=size>1024&&size<32*1024*1024&&!posix_memalign(&blob,64,size)&&fread(blob,1,size,f)==(size_t)size;
        fclose(f);if(!ok||itofs_model_init(&model,blob,size))return false;
        itofs_limits_t limits={ITOFE_MAX_TOKENS,24,16,0};size_t hb=0,bb=0;
        itofs_arena_bytes(&model,&limits,&hb,&bb);
        if(hb>32*1024*1024||bb>32*1024*1024||posix_memalign(&hot,64,hb)||posix_memalign(&bulk,64,bb))return false;
        return itofs_init(&context,&model,&limits,hot,hb,bulk,bb)==0&&model.sr==24000;
    }
};
static bool cancelled(const std::string &path){return !running||(!path.empty()&&access(path.c_str(),F_OK)==0);}
// The upstream data reader retains pointers into the packed dictionary.
alignas(64) static const unsigned char english[] = {
#include "english.inc"
};

using Utterances = std::vector<std::vector<int>>;

// Re-phonemize both halves when a sentence exceeds the model window. Avoid
// clipping the final word or losing the tail of a very long first half.
static bool tokenize(const std::string &text, bool ipa, Utterances &out) {
    if (text.empty() || text.find('\0') != std::string::npos) return false;
    uint8_t ids[ITOFE_MAX_TOKENS];
    int n = ipa ? itofe_symbols(text.c_str(), ids, sizeof ids)
                : itofe_text_to_ids(text.c_str(), ids, sizeof ids);
    if (n == ITOFE_E_TOO_LONG && !ipa) {
        size_t mid = text.size() / 2;
        size_t left = text.find_last_of(" \t\r\n", mid);
        size_t right = text.find_first_of(" \t\r\n", mid);
        size_t split = left == std::string::npos || (right != std::string::npos && right-mid < mid-left)
                     ? right : left;
        if (split == std::string::npos) return false;
        size_t last = text.find_last_not_of(" \t\r\n", split);
        size_t next = text.find_first_not_of(" \t\r\n", split);
        if (last == std::string::npos || next == std::string::npos) return false;
        return tokenize(text.substr(0, last+1), false, out)
            && tokenize(text.substr(next), false, out);
    }
    if (n < 2) return false;
    out.emplace_back(ids, ids+n);
    return true;
}
static bool render(Ito &engine,const std::string &input,const std::string &output,double speed,double volume,double lead,
                   const std::string &cancel="",const std::string &voice="ItoFemale",double pitch=1,bool ipa=false,bool precise=false){
    if(voice!="ItoFemale"||pitch!=1||cancelled(cancel))return false;
    std::ifstream source(input.c_str(),std::ios::binary|std::ios::ate);
    if(!source||source.tellg()<=0||source.tellg()>16384)return false;source.seekg(0);
    std::string text((std::istreambuf_iterator<char>(source)),std::istreambuf_iterator<char>());Utterances parts;
    if(!tokenize(text,ipa,parts)||cancelled(cancel))return false;
    std::string temporary=output+".ito.XXXXXX";int fd=mkstemp(&temporary[0]);if(fd<0)return false;
    FILE*f=fdopen(fd,"w+b");if(!f){close(fd);unlink(temporary.c_str());return false;}
    uint32_t frames=0;header(f,24000,0);short pcm[24000];bool ok=true;
    unsigned guard=(unsigned)(24*lead);
    memset(pcm,0,sizeof pcm);while(guard){unsigned n=guard>24000?24000:guard;if(fwrite(pcm,2,n,f)!=n){ok=false;break;}frames+=n;guard-=n;}
    sonicStream sonic=sonicCreateStream(24000,1);if(!sonic)ok=false;else sonicSetSpeed(sonic,speed);
    auto drain=[&](){int n;while((n=sonicReadShortFromStream(sonic,pcm,24000))>0){
        if(frames+(unsigned)n>24000*300)return false;
        for(int i=0;i<n;i++)pcm[i]=(short)std::lround(pcm[i]*volume);
        if(fwrite(pcm,2,n,f)!=(size_t)n)return false;frames+=n;
    }return true;};
    engine.context.act_bits = precise ? 16 : 8;
    for (const auto &part : parts) {
        if (!ok || cancelled(cancel)) { ok=false; break; }
        if(itofs_begin(&engine.context,part.data(),part.size(),0,1)<0){ok=false;break;}
        while(ok&&!cancelled(cancel)){
            int n=itofs_next_chunk(&engine.context,pcm,24000);if(n<0){ok=false;break;}if(!n)break;
            ok=sonicWriteShortToStream(sonic,pcm,n)&&drain();
        }
        if(cancelled(cancel))ok=false;
    }
    if(ok){sonicFlushStream(sonic);ok=drain();}if(sonic)sonicDestroyStream(sonic);
    if(ok&&frames>(uint32_t)(24*lead))header(f,24000,frames);else ok=false;
    bool output_failed=ferror(f)!=0;
    if(fclose(f)||output_failed)ok=false;
    if(!ok||cancelled(cancel)){unlink(temporary.c_str());return false;}
    if(rename(temporary.c_str(),output.c_str())){unlink(temporary.c_str());return false;}return true;
}
static bool valid_mode(const std::string &mode) {
    return mode=="text" || mode=="ipa" || mode=="text16" || mode=="ipa16";
}
static bool is_ipa(const std::string &mode) { return mode=="ipa" || mode=="ipa16"; }
static bool high_precision(const std::string &mode) { return mode=="text16" || mode=="ipa16"; }
#include "worker.inc"
int main(int argc,char**argv){
    std::string input,output,daemon,data,inspect,mode="text";
    double speed=1,volume=1,lead=0,idle=120;
    for(int i=1;i<argc;i+=2){if(i+1>=argc)return 2;std::string key=argv[i];
        if(key=="--input")input=argv[i+1];else if(key=="--output")output=argv[i+1];
        else if(key=="--daemon")daemon=argv[i+1];else if(key=="--data")data=argv[i+1];
        else if(key=="--inspect")inspect=argv[i+1];else if(key=="--format")mode=argv[i+1];
        else if(key=="--speed"){if(!number(argv[i+1],.25,2,speed))return 2;}
        else if(key=="--volume"){if(!number(argv[i+1],0,1,volume))return 2;}
        else if(key=="--lead-in-ms"){if(!number(argv[i+1],0,2000,lead))return 2;}
        else if(key=="--idle-seconds"){if(!number(argv[i+1],1,600,idle))return 2;}
        else return 2;
    }
    char exe[4096];ssize_t n=readlink("/proc/self/exe",exe,sizeof exe-1);if(n<=0)return 2;exe[n]=0;std::string dir=exe;dir=dir.substr(0,dir.find_last_of('/'));
    if(data.empty())data=dir+"/ito_female_esp32s3.bin";
    if (itofe_init(english, sizeof english) != ITOFE_OK || !valid_mode(mode)) return 2;
    // Inspect exactly what would enter the neural model, without any weights.
    if (!inspect.empty()) {
        Utterances parts;
        if (inspect.size()>16384 || !tokenize(inspect,is_ipa(mode),parts)) return 1;
        for (const auto &part : parts) {
            for (size_t i=0;i<part.size();i++) printf("%s%d",i ? "," : "",part[i]);
            putchar('\n');
        }
        return 0;
    }
    Ito engine;if(!engine.load(data)){fprintf(stderr,"Ito: cannot load compatible female voice file\n");return 1;}
    if(!daemon.empty())return serve(engine,daemon,(unsigned)idle);
    if(input.empty()||output.empty())return 2;return render(engine,input,output,speed,volume,lead,"","ItoFemale",1,is_ipa(mode),high_precision(mode))?0:1;
}
