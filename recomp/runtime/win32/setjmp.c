/* The C runtime's setjmp / longjmp for recompiled code (Silent Hill 2's libjpeg leaves a bad image through them).
 *
 * The lifter (tools/lift.py call()) wraps each call to _setjmp3 / _setjmp in a host _setjmp: the host jmp_buf it uses
 * belongs to the guest jmp_buf the game passes (one entry per guest buffer, per thread). The import itself stores the
 * guest's callee-saved registers and stack in that buffer and returns 0. longjmp puts them back, sets eax to the value
 * (0 becomes 1, as in C) and jumps on the host to the same call site, which reloads the registers and carries on just
 * after the call, as the x86 code would. Host frames in between are dropped, as Windows' longjmp drops guest frames. */
#include "w32.h"
#include <setjmp.h>

#define SJ_MAX 64
struct sj { uint32_t env; int used; jmp_buf hb; };
static __thread struct sj sj_tab[SJ_MAX];
static __thread unsigned sj_next;

static struct sj *sj_find(uint32_t env, int make)
{
    for (unsigned k = 0; k < SJ_MAX; k++) if (sj_tab[k].used && sj_tab[k].env == env) return &sj_tab[k];
    if (!make) return 0;
    for (unsigned k = 0; k < SJ_MAX; k++) if (!sj_tab[k].used) { sj_tab[k].used = 1; sj_tab[k].env = env; return &sj_tab[k]; }
    struct sj *e = &sj_tab[sj_next++ % SJ_MAX]; e->env = env; return e;      /* full: reuse the oldest */
}
/* (lifted code) the host jmp_buf for the guest buffer in the call's first argument; the return address is pushed */
void *rt_sj_site(Ctx *c) { return &sj_find(rt_r32(G_MEM, c->esp + 4), 1)->hb; }

/* the guest buffer (MSVC's _JUMP_BUFFER): Ebp, Ebx, Edi, Esi, Esp, Eip, then the SEH registration, try level, cookie */
static void sj_save(Ctx *c)
{
    uint32_t env = ARG(0);
    rt_w32(G_MEM, env + 0, c->ebp); rt_w32(G_MEM, env + 4, c->ebx); rt_w32(G_MEM, env + 8, c->edi); rt_w32(G_MEM, env + 12, c->esi);
    rt_w32(G_MEM, env + 16, c->esp + 4); rt_w32(G_MEM, env + 20, rt_r32(G_MEM, c->esp));
    rt_w32(G_MEM, env + 24, rt_r32(G_MEM, c->fs_base)); rt_w32(G_MEM, env + 28, 0xffffffffu);
    rt_w32(G_MEM, env + 32, 0x56433230u);                       /* "VC20": MSVC's cookie */
    RETC(0);
}
static void sj_jump(Ctx *c)
{
    uint32_t env = ARG(0), val = ARG(1);
    struct sj *e = sj_find(env, 0);
    if (!e) { rt_unhandled(c, rt_r32(G_MEM, c->esp), "longjmp to a buffer no setjmp filled"); return; }
    c->ebp = rt_r32(G_MEM, env + 0); c->ebx = rt_r32(G_MEM, env + 4); c->edi = rt_r32(G_MEM, env + 8); c->esi = rt_r32(G_MEM, env + 12);
    c->esp = rt_r32(G_MEM, env + 16);
    rt_w32(G_MEM, c->fs_base, rt_r32(G_MEM, env + 24));     /* the SEH chain as it was at setjmp */
    c->eax = val ? val : 1;
    if (getenv("W32_SJLOG")) fprintf(stderr, "w32: longjmp(%08x, %u) to %08x\n", env, val, rt_r32(G_MEM, env + 20));
    _longjmp(e->hb, 1);
}
IMPL(msvcr70, _setjmp3) { sj_save(c); }
IMPL(msvcr70, _setjmp) { sj_save(c); }
IMPL(msvcr70, longjmp) { sj_jump(c); }
IMPL(msvcr71, _setjmp3) { sj_save(c); }
IMPL(msvcr71, _setjmp) { sj_save(c); }
IMPL(msvcr71, longjmp) { sj_jump(c); }
IMPL(msvcrt, _setjmp3) { sj_save(c); }
IMPL(msvcrt, _setjmp) { sj_save(c); }
IMPL(msvcrt, longjmp) { sj_jump(c); }

/* the program's own _setjmp3 and longjmp (Silent Hill 4 links its C runtime in): lift.py, sh_game.c */
void rt_sj_save(Ctx *c) { sj_save(c); }
void rt_sj_jump(Ctx *c) { sj_jump(c); }

/* (loader.c) imports served here even when the DLL is recompiled with the game */
int w32_runtime_owned(const char *fn) { return !strcmp(fn, "_setjmp3") || !strcmp(fn, "_setjmp") || !strcmp(fn, "longjmp"); }
