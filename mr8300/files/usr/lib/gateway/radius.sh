#!/bin/sh
# FreeRADIUS runs from a copy of its own configuration, with UniFi's clients, users and ports put in.
E=/etc/gateway; R=/tmp/radius; . $E/radius/ports
rm -rf $R; cp -r /etc/freeradius3 $R; chmod 700 $R
cp $E/radius/clients.conf $R/clients.conf
mkdir -p $R/mods-config/files; cp $E/radius/users $R/mods-config/files/authorize
C=$E/state/radius-cert
[ -f $C.pem ] || openssl req -x509 -newkey rsa:2048 -nodes -days 7300 -subj "/CN=gateway" -keyout $C.key -out $C.pem 2>/dev/null
cat > $R/sites-enabled/default <<X
server default {
	listen {
		type = auth
		ipaddr = *
		port = $auth
	}
	listen {
		type = acct
		ipaddr = *
		port = $acct
	}
	authorize {
		preprocess
		chap
		mschap
		eap {
			ok = return
		}
		files
		pap
	}
	authenticate {
		Auth-Type PAP {
			pap
		}
		Auth-Type CHAP {
			chap
		}
		Auth-Type MS-CHAP {
			mschap
		}
		eap
	}
	accounting {
		ok
	}
}
X
cat > $R/sites-enabled/inner-tunnel <<X
server inner-tunnel {
	authorize {
		chap
		mschap
		eap {
			ok = return
		}
		files
		pap
	}
	authenticate {
		Auth-Type PAP {
			pap
		}
		Auth-Type CHAP {
			chap
		}
		Auth-Type MS-CHAP {
			mschap
		}
		eap
	}
}
X
cat > $R/mods-enabled/eap <<X
eap {
	default_eap_type = peap
	timer_expire = 60
	tls-config tls-common {
		private_key_file = $C.key
		certificate_file = $C.pem
		tls_min_version = "1.2"
		tls_max_version = "1.2"
	}
	peap {
		tls = tls-common
		default_eap_type = mschapv2
		use_tunneled_reply = yes
		virtual_server = inner-tunnel
	}
	ttls {
		tls = tls-common
		default_eap_type = mschapv2
		use_tunneled_reply = yes
		virtual_server = inner-tunnel
	}
	mschapv2 {
	}
}
X
