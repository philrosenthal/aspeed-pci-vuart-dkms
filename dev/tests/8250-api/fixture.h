/* SPDX-License-Identifier: GPL-2.0 */
#ifndef ASPEED_TEST_FIXTURE_H
#define ASPEED_TEST_FIXTURE_H

extern struct uart_8250_port core_ports[4];
extern const struct uart_8250_port *last_template;
extern int next_line, accessor_calls, nr_events, events[6];

#endif
