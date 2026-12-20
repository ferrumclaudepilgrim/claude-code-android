/*
 * claude-code-android native handoff, derived from GT's compiled launcher.
 * Copyright (c) 2026 George Taylor Buchanan. MIT license: native/LICENSE.
 * Upstream: gtbuchanan/claude-code-termux@79a3d2f7fb951118bb4e0a258c105525c8fbe743.
 *
 * The Bash wrapper retains update/selection policy. This small Bionic helper
 * preserves argv[0], pins the selected payload for child re-execution, and
 * replaces the Bionic execution preload before entering glibc. GT's exact
 * interposers (execpath-shim.c, launcher-shim.c) send every start of Claude's
 * binary here, avoiding a shell shebang.
 */
#define _GNU_SOURCE
#include <dirent.h>
#include <errno.h>
#include <fcntl.h>
#include <limits.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/file.h>
#include <sys/stat.h>
#include <sys/types.h>
#include <unistd.h>

#ifndef CC_PREFIX
#define CC_PREFIX "/data/data/com.termux/files/usr"
#endif
#define RUNTIME_DIR CC_PREFIX "/libexec/claude-code-android"
#define EXEC_SHIM RUNTIME_DIR "/execpath.so"

static int error(const char *reason, int status) {
  fprintf(stderr, "[claude] native launcher: %s\n", reason);
  return status;
}
static int join(char *out, size_t cap, const char *a, const char *b) {
  int n=snprintf(out,cap,"%s/%s",a,b);
  return n>0 && (size_t)n<cap;
}
static int plain_file(const char *path) {
  struct stat st;
  return lstat(path,&st)==0 && S_ISREG(st.st_mode) && st.st_uid==geteuid();
}
static int plain_dir(const char *path) {
  struct stat st;
  return lstat(path,&st)==0 && S_ISDIR(st.st_mode) && st.st_uid==geteuid();
}
static int digits(const char *p) {
  if (!p || !*p) return 0;
  for (;*p;p++) if (*p<'0'||*p>'9') return 0;
  return 1;
}
static int version_name(const char *p) {
  if (!p) return 0;
  for (int part=0;part<3;part++) {
    if (*p<'0'||*p>'9') return 0;
    while (*p>='0'&&*p<='9') p++;
    if (part<2) { if (*p!='.') return 0; p++; }
  }
  return *p=='\0';
}
/* Read only an exact recorded PID's start time, never cmdline/environment. */
static int process_start(pid_t pid, char out[32]) {
  char path[64],buf[2048];
  snprintf(path,sizeof(path),"/proc/%ld/stat",(long)pid);
  int fd=open(path,O_RDONLY|O_CLOEXEC);
  if (fd<0) return errno==ENOENT?0:-1;
  ssize_t n=read(fd,buf,sizeof(buf)-1); int saved=errno; close(fd); errno=saved;
  if (n<=0) return -1;
  buf[n]='\0'; char *tail=strrchr(buf,')');
  if (!tail||tail[1]!=' ') return -1;
  char *save=NULL,*token=strtok_r(tail+2," ",&save);
  for (int field=3;field<22 && token;field++) token=strtok_r(NULL," ",&save);
  if (!token||!digits(token)||strlen(token)>=32) return -1;
  strcpy(out,token); return 1;
}
static int lock_state(const char *state, char leases[PATH_MAX]) {
  char lock[PATH_MAX];
  if (!state||state[0]!='/'||!plain_dir(state)||
      !join(lock,sizeof(lock),state,".lease.lock")||
      !join(leases,PATH_MAX,state,".in-use")) return -1;
  if (mkdir(leases,0700)!=0 && errno!=EEXIST) return -1;
  if (!plain_dir(leases)) return -1;
  int fd=open(lock,O_RDWR|O_CREAT|O_CLOEXEC|O_NOFOLLOW,0600);
  if (fd<0) return -1;
  if (flock(fd,LOCK_EX)!=0) { close(fd); return -1; }
  return fd;
}
static int register_payload(const char *state, const char *payload) {
  char leases[PATH_MAX],canonical_state[PATH_MAX],canonical_payload[PATH_MAX];
  int lock=lock_state(state,leases);
  if (lock<0) return -1;
  int ok=0;
  if (!payload||!plain_file(payload)||!realpath(state,canonical_state)||
      !realpath(payload,canonical_payload)) goto done;
  size_t n=strlen(canonical_state);
  if (strncmp(canonical_payload,canonical_state,n)!=0||canonical_payload[n]!='/'||
      strchr(canonical_payload+n+1,'/')!=NULL) goto done;
  char start[32],name[32],lease[PATH_MAX],record[PATH_MAX+40];
  if (process_start(getpid(),start)!=1) goto done;
  snprintf(name,sizeof(name),"%ld",(long)getpid());
  if (!join(lease,sizeof(lease),leases,name)) goto done;
  int count=snprintf(record,sizeof(record),"%s %s\n",start,canonical_payload+n+1);
  if (count<0||(size_t)count>=sizeof(record)) goto done;
  int fd=open(lease,O_WRONLY|O_CREAT|O_TRUNC|O_CLOEXEC|O_NOFOLLOW,0600);
  if (fd<0) goto done;
  ssize_t wrote=write(fd,record,(size_t)count); int closed=close(fd);
  ok=wrote==count && closed==0;
done:
  close(lock);
  return ok?0:-1;
}
static int prune_state(const char *state,const char *keep,const char *previous) {
  if (!version_name(keep)||(!version_name(previous)&&strcmp(previous,"-")!=0))
    return error("invalid retention request",64);
  char leases[PATH_MAX]; int lock=lock_state(state,leases);
  if (lock<0) return error("cannot coordinate retention",70);
  DIR *dir=opendir(leases);
  if (!dir) { close(lock); return error("cannot inspect payload leases",70); }
  struct dirent *entry; int live=0;
  while ((entry=readdir(dir))!=NULL) {
    if (entry->d_name[0]=='.') continue;
    if (!digits(entry->d_name)) { live=1; continue; }
    long value=strtol(entry->d_name,NULL,10);
    if (value<=0||value>INT_MAX) { live=1; continue; }
    char path[PATH_MAX],record[PATH_MAX+40],actual[32];
    if (!join(path,sizeof(path),leases,entry->d_name)||!plain_file(path)) { live=1; continue; }
    FILE *file=fopen(path,"r");
    if (!file) { live=1; continue; }
    char *row=fgets(record,sizeof(record),file); int extra=fgetc(file); fclose(file);
    if (!row||extra!=EOF) { live=1; continue; }
    char *space=strchr(record,' ');
    if (!space) { live=1; continue; }
    *space='\0';
    if (!digits(record)) { live=1; continue; }
    int status=process_start((pid_t)value,actual);
    if (status<0) { live=1; continue; }
    if (status==1 && strcmp(actual,record)==0) { live=1; continue; }
    if (unlink(path)!=0 && errno!=ENOENT) live=1;
  }
  closedir(dir);
  if (live) { close(lock); puts("deferred-live"); return 0; }
  dir=opendir(state);
  if (!dir) { close(lock); return error("cannot inspect retained versions",70); }
  int failed=0;
  while ((entry=readdir(dir))!=NULL) {
    if (!version_name(entry->d_name)||strcmp(entry->d_name,keep)==0||strcmp(entry->d_name,previous)==0) continue;
    char path[PATH_MAX];
    if (!join(path,sizeof(path),state,entry->d_name)) { failed=1; continue; }
    if (plain_file(path) && unlink(path)!=0 && errno!=ENOENT) failed=1;
  }
  closedir(dir); close(lock);
  if (failed) return error("some old payloads could not be removed",70);
  puts("pruned"); return 0;
}
/* GT's interposers are loaded here when they sent a start of Claude's binary
 * here. Their "is this the launcher?" test compares /proc/self/exe with the
 * launcher path built into them, which goes through RUNTIME_DIR, a symlink to
 * the versioned runtime folder, so it never matches, and this launcher's own
 * start of the payload would come back here forever. Restart once without
 * them; the rest of LD_PRELOAD (Termux's execution support) stays. */
static int restart_without_interposers(char **argv) {
  static const char ours[]=RUNTIME_DIR "/";
  const char *preload=getenv("LD_PRELOAD"),*p;
  char kept[8192]; size_t used=0; int removed=0;
  if (!preload) return 0;
  kept[0]='\0';
  for (p=preload; *p; ) {
    size_t n=strcspn(p,": ");
    if (n>=sizeof(ours)-1 && strncmp(p,ours,sizeof(ours)-1)==0) removed=1;
    else if (n>0) {
      if (used+n+2>sizeof(kept)) return error("preload list too long",70);
      if (used) kept[used++]=':';
      memcpy(kept+used,p,n); used+=n; kept[used]='\0';
    }
    p+=n;
    while (*p==':'||*p==' ') p++;
  }
  if (!removed) return 0;
  /* Android 8's loader reads an empty LD_PRELOAD as a library path. */
  if ((used ? setenv("LD_PRELOAD",kept,1) : unsetenv("LD_PRELOAD"))!=0)
    return error("cannot prepare native environment",70);
  execv("/proc/self/exe",argv);
  return error("launcher could not restart",127);
}
int main(int argc,char **argv) {
  const char *manage=getenv("CC_NATIVE_MANAGE");
  if (manage&&strcmp(manage,"1")==0) {
    if (argc!=5||strcmp(argv[1],"--cc-prune-state")!=0) return error("invalid management request",64);
    return prune_state(argv[2],argv[3],argv[4]);
  }
  int restart=restart_without_interposers(argv);
  if (restart!=0) return restart;
  const char *payload=getenv("CC_NATIVE_PAYLOAD"),*state=getenv("CC_NATIVE_STATE");
  if (!payload||!*payload||!state||!*state) return error("selected payload/state is unset",64);
  if (!plain_file(EXEC_SHIM)) return error("execution component missing; rerun installer",70);
  if (register_payload(state,payload)!=0) return error("selected payload unavailable; rerun claude",70);
  if (setenv("TMPDIR",CC_PREFIX "/tmp",0)!=0||setenv("CLAUDE_CODE_TMPDIR",CC_PREFIX "/tmp",0)!=0||
      setenv("DISABLE_AUTOUPDATER","1",1)!=0||setenv("LD_PRELOAD",EXEC_SHIM,1)!=0)
    return error("cannot prepare native environment",70);
  execv(payload,argv);
  return error("selected payload could not execute",127);
}
