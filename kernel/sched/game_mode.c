// SPDX-License-Identifier: GPL-2.0
/*
 * Automatic game mode.
 *
 * While a Unity-based game is the foreground app (oom_score_adj == 0) and the
 * screen is on, relax two power-saving defaults that cause frame-time jitter:
 *   - cluster deepest idle state is no longer forced (lower wake latency)
 *   - schedutil drops its up-rate limit and uses a bit more frequency headroom
 *
 * Everything is restored when the game leaves the foreground, exits, or the
 * screen turns off. A 2 s watchdog guarantees the mode can never get stuck.
 *
 * Runtime control: /sys/module/game_mode/parameters/{enable,active}
 */
#define pr_fmt(fmt) "game_mode: " fmt

#include <linux/game_mode.h>
#include <linux/init.h>
#include <linux/moduleparam.h>
#include <linux/msm_drm_notify.h>
#include <linux/notifier.h>
#include <linux/pid.h>
#include <linux/sched.h>
#include <linux/sched/signal.h>
#include <linux/spinlock.h>
#include <linux/string.h>
#include <linux/workqueue.h>
#include <soc/qcom/lpm_levels.h>

#define GAME_WATCH_INTERVAL	msecs_to_jiffies(2000)

bool game_mode_on __read_mostly;
static bool user_enable = true;
static bool screen_on = true;
static bool usable;		/* set once the screen notifier is registered */
static bool saved_deepest;
static pid_t game_tgid;		/* 0 == none; protected by game_lock */
static DEFINE_SPINLOCK(game_lock);

module_param_named(enable, user_enable, bool, 0644);
module_param_named(active, game_mode_on, bool, 0444);

static void game_watch_fn(struct work_struct *work);
static DECLARE_DELAYED_WORK(game_watch, game_watch_fn);

/* Both helpers below must be called with game_lock held. */
static void __game_mode_start(pid_t tgid)
{
	game_tgid = tgid;
	if (game_mode_on)
		return;

	saved_deepest = lpm_cluster_deepest_state_enabled();
	lpm_cluster_use_deepest_state(false);
	WRITE_ONCE(game_mode_on, true);
	schedule_delayed_work(&game_watch, GAME_WATCH_INTERVAL);
	pr_info("on (tgid %d)\n", tgid);
}

static void __game_mode_stop(void)
{
	if (!game_mode_on)
		return;

	WRITE_ONCE(game_mode_on, false);
	game_tgid = 0;
	lpm_cluster_use_deepest_state(saved_deepest);
	pr_info("off\n");
}

static void game_watch_fn(struct work_struct *work)
{
	unsigned long flags;
	struct task_struct *p;
	bool alive = false;
	pid_t tgid;

	spin_lock_irqsave(&game_lock, flags);
	tgid = game_tgid;
	spin_unlock_irqrestore(&game_lock, flags);
	if (!tgid)
		return;

	rcu_read_lock();
	p = find_task_by_pid_ns(tgid, &init_pid_ns);
	if (p && p->signal && !(p->flags & PF_EXITING) &&
	    READ_ONCE(p->signal->oom_score_adj) == 0)
		alive = true;
	rcu_read_unlock();

	spin_lock_irqsave(&game_lock, flags);
	if (game_tgid != tgid) {
		/* Retargeted to another game meanwhile: keep watching. */
		if (game_tgid)
			schedule_delayed_work(&game_watch, GAME_WATCH_INTERVAL);
	} else if (!alive || !READ_ONCE(screen_on) || !READ_ONCE(user_enable)) {
		__game_mode_stop();
	} else {
		schedule_delayed_work(&game_watch, GAME_WATCH_INTERVAL);
	}
	spin_unlock_irqrestore(&game_lock, flags);
}

static void game_mode_note_task(struct task_struct *p)
{
	unsigned long flags;
	pid_t tgid;

	if (!READ_ONCE(usable) || !READ_ONCE(user_enable) ||
	    !READ_ONCE(screen_on) || !p->signal)
		return;

	/* Only the foreground app can be "the game". */
	if (READ_ONCE(p->signal->oom_score_adj) != 0)
		return;

	tgid = task_tgid_nr(p);
	if (READ_ONCE(game_tgid) == tgid)	/* already tracking: skip scan */
		return;

	if (!task_is_unity_game(p))
		return;

	spin_lock_irqsave(&game_lock, flags);
	if (game_tgid != tgid)
		__game_mode_start(tgid);
	spin_unlock_irqrestore(&game_lock, flags);
}

void game_mode_oom_adj(struct task_struct *p, int adj)
{
	unsigned long flags;

	if (adj == 0) {
		game_mode_note_task(p);
		return;
	}

	/* Tracked game left the foreground: stop right away. */
	if (READ_ONCE(game_tgid) && READ_ONCE(game_tgid) == task_tgid_nr(p)) {
		spin_lock_irqsave(&game_lock, flags);
		if (game_tgid == task_tgid_nr(p))
			__game_mode_stop();
		spin_unlock_irqrestore(&game_lock, flags);
	}
}

void game_mode_note_comm(struct task_struct *p, const char *name)
{
	if (name[0] == 'U' && !strncmp(name, "Unity", 5))
		game_mode_note_task(p);
}

static int game_drm_cb(struct notifier_block *nb, unsigned long action,
		       void *data)
{
	unsigned long flags;
	int *blank;

	if (action != MSM_DRM_EARLY_EVENT_BLANK || !data)
		return NOTIFY_OK;

	blank = ((struct msm_drm_notifier *)data)->data;
	if (!blank)
		return NOTIFY_OK;

	if (*blank == MSM_DRM_BLANK_UNBLANK) {
		WRITE_ONCE(screen_on, true);
	} else {
		WRITE_ONCE(screen_on, false);
		spin_lock_irqsave(&game_lock, flags);
		__game_mode_stop();
		spin_unlock_irqrestore(&game_lock, flags);
	}

	return NOTIFY_OK;
}

static struct notifier_block game_drm_nb = {
	.notifier_call = game_drm_cb,
	.priority = INT_MAX,
};

static int __init game_mode_init(void)
{
	int ret = msm_drm_register_client(&game_drm_nb);

	if (ret) {
		pr_err("cannot register screen notifier (%d), disabled\n", ret);
		return 0;
	}
	WRITE_ONCE(usable, true);
	return 0;
}
late_initcall(game_mode_init);
