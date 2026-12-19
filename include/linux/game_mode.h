/* SPDX-License-Identifier: GPL-2.0 */
#ifndef _LINUX_GAME_MODE_H
#define _LINUX_GAME_MODE_H

#include <linux/compiler.h>
#include <linux/types.h>

struct task_struct;

/* True if @p belongs to a Unity-based foreground-capable app. */
bool task_is_unity_game(struct task_struct *p);

#ifdef CONFIG_GAME_MODE
extern bool game_mode_on;

static inline bool game_mode_active(void)
{
	return READ_ONCE(game_mode_on);
}

/* A task's oom_score_adj was just written (adj 0 == foreground app). */
void game_mode_oom_adj(struct task_struct *p, int adj);

/* A task was renamed; cheap prefix check, scans only for "Unity*" names. */
void game_mode_note_comm(struct task_struct *p, const char *name);
#else
static inline bool game_mode_active(void) { return false; }
static inline void game_mode_oom_adj(struct task_struct *p, int adj) {}
static inline void game_mode_note_comm(struct task_struct *p, const char *name) {}
#endif

#endif /* _LINUX_GAME_MODE_H */
