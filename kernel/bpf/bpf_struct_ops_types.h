/* SPDX-License-Identifier: GPL-2.0 */
/* internal file - do not include directly */

/*
 * No struct_ops types are registered in this kernel: the TCP congestion
 * control hooks (bpf_tcp_ca) depend on TCP changes that were not backported.
 */
