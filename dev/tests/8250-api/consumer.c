/* SPDX-License-Identifier: GPL-2.0 */
/* Calls the real compatibility header, not a reimplementation of its shim. */
#include "8250_pcilib.h"
#include <linux/err.h>
#include "fixture.h"

#define CHECK(condition) do { if (!(condition)) return __LINE__; } while (0)

int main(void)
{
	struct uart_8250_port template = { 0 };
	struct uart_8250_port *first, *second, *failed;

	next_line = 0;
	first = serial8250_register_8250_port(&template);
	CHECK(first == &core_ports[0] && first != &template);
	CHECK(last_template == &template);

	next_line = 3;
	second = serial8250_register_8250_port(&template);
	CHECK(second == &core_ports[3] && second != first);

	next_line = -5;
	failed = serial8250_register_8250_port(&template);
	CHECK(IS_ERR(failed) && PTR_ERR(failed) == -5);
	/* No accessor call for a negative line (or in native pointer mode). */
	CHECK(accessor_calls == (ASPEED_DKMS_LINE_API ? 2 : 0));

	serial8250_suspend_port(first);
	serial8250_suspend_port(second);
	serial8250_resume_port(first);
	serial8250_resume_port(second);
	/* Model the caller's reverse error unwind, not actual driver execution. */
	serial8250_unregister_port(second);
	serial8250_unregister_port(first);
	CHECK(nr_events == 6);
	CHECK(events[0] == 10 && events[1] == 13);
	CHECK(events[2] == 20 && events[3] == 23);
	CHECK(events[4] == 33 && events[5] == 30);
	return 0;
}
