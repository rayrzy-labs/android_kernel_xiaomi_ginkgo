#ifdef CONFIG_PRINTK_DISABLE_MSG

/*
 * Pull these in first, so that their declarations are not mangled by the
 * macros below and they do not redefine them afterwards.
 */
#include <linux/device.h>
#include <linux/printk.h>

#ifndef __PRINTK_DISABLE_MSG_H
#define __PRINTK_DISABLE_MSG_H
/* Never called: it only keeps the arguments of a disabled message "used". */
static inline void printk_disabled(int unused, ...) { }

#define no_msg(...)					\
do {							\
	if (0)						\
		printk_disabled(0, ##__VA_ARGS__);	\
} while (0)
#endif

#undef printk
#undef pr_info
#undef pr_err
#undef pr_warn
#undef pr_dbg
#undef pr_debug

#define printk(fmt, ...)	no_msg(fmt, ##__VA_ARGS__)
#define pr_info(fmt, ...)	no_msg(fmt, ##__VA_ARGS__)
#define pr_err(fmt, ...)	no_msg(fmt, ##__VA_ARGS__)
#define pr_warn(fmt, ...)	no_msg(fmt, ##__VA_ARGS__)
#define pr_dbg(fmt, ...)	no_msg(fmt, ##__VA_ARGS__)
#define pr_debug(fmt, ...)	no_msg(fmt, ##__VA_ARGS__)

#undef dev_info
#undef dev_dbg
#undef dev_err
#undef dev_err_ratelimited

#define dev_info(dev, fmt, ...)			no_msg(dev, fmt, ##__VA_ARGS__)
#define dev_dbg(dev, fmt, ...)			no_msg(dev, fmt, ##__VA_ARGS__)
#define dev_err(dev, fmt, ...)			no_msg(dev, fmt, ##__VA_ARGS__)
#define dev_err_ratelimited(dev, fmt, ...)	no_msg(dev, fmt, ##__VA_ARGS__)

#undef qg_dbg
#undef smblib_dbg

#define qg_dbg(chip, reason, fmt, ...)		no_msg(chip, reason, fmt, ##__VA_ARGS__)
#define smblib_dbg(chg, reason, fmt, ...)	no_msg(chg, reason, fmt, ##__VA_ARGS__)

#endif
