/* SPDX-License-Identifier: GPL-2.0 */
/* Fake core, separate translation unit: kernel exports are NOT modeled here. */
#include <linux/serial_8250.h>
#include <linux/err.h>
#include "fixture.h"

struct uart_8250_port core_ports[4] = {
	[0].port.line = 0,
	[3].port.line = 3,
};
const struct uart_8250_port *last_template;
int next_line, accessor_calls, nr_events, events[6];

#if FIXTURE_POINTER_API
struct uart_8250_port *serial8250_register_8250_port(const struct uart_8250_port *up)
{
	last_template = up;
	return next_line < 0 ? ERR_PTR(next_line) : &core_ports[next_line];
}
#define PORT_ARG struct uart_8250_port *up
#define PORT_LINE (up->port.line)
#else
int serial8250_register_8250_port(const struct uart_8250_port *up)
{
	last_template = up;
	return next_line;
}
#ifndef OMIT_ACCESSOR
struct uart_8250_port *serial8250_get_port(int line)
{
	accessor_calls++;
	return &core_ports[line];
}
#endif
#define PORT_ARG int line
#define PORT_LINE line
#endif

static void log_event(int code)
{
	if (nr_events < 6)
		events[nr_events] = code;
	nr_events++;
}

void serial8250_suspend_port(PORT_ARG) { log_event(10 + PORT_LINE); }
void serial8250_resume_port(PORT_ARG) { log_event(20 + PORT_LINE); }
void serial8250_unregister_port(PORT_ARG) { log_event(30 + PORT_LINE); }
