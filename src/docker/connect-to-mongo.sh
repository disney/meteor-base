#!/bin/bash

set -o errexit

cd $SCRIPTS_FOLDER

if [ -n "${MONGO_URL:-}" ]; then # Check for MongoDB connection if MONGO_URL is set
	# Poll until we can successfully open a connection to MongoDB. This uses only
	# Node’s built-in modules, so that it works with every Node version used by
	# the supported Meteor releases and needs no dependencies.
	echo 'Connecting to MongoDB...'
	node <<- 'EOJS'
	const dns = require('dns');
	const net = require('net');

	// Parse a MongoDB connection string into a list of { host, port } or { path }
	// targets; mongodb+srv: URLs are resolved via DNS SRV records
	function getTargets(url, callback) {
		const match = /^mongodb(\+srv)?:\/\/([^/?]*)/.exec(url);
		if (!match) {
			return callback(new Error('MONGO_URL is not a valid MongoDB connection string'));
		}
		const isSrv = Boolean(match[1]);
		const authority = match[2].slice(match[2].lastIndexOf('@') + 1); // Drop credentials
		const hosts = authority.split(',').map(function(host) {
			if (/\.sock$/.test(host)) {
				return { path: decodeURIComponent(host) };
			}
			const hostMatch = /^(\[[^\]]+\]|[^:]+)(?::(\d+))?$/.exec(host);
			return {
				host: hostMatch[1].replace(/^\[|\]$/g, ''), // Unwrap IPv6 literals
				port: hostMatch[2] ? Number(hostMatch[2]) : 27017
			};
		});
		if (!isSrv) {
			return callback(null, hosts);
		}
		dns.resolveSrv('_mongodb._tcp.' + hosts[0].host, function(err, records) {
			if (err) {
				return callback(err);
			}
			callback(null, records.map(function(record) {
				return { host: record.name, port: record.port };
			}));
		});
	}

	function canConnect(target, callback) {
		const socket = net.connect(target);
		socket.setTimeout(5000);
		socket.once('connect', function() {
			socket.destroy();
			callback(null);
		});
		socket.once('timeout', function() {
			socket.destroy();
			callback(new Error('Timed out connecting to ' + (target.path || target.host + ':' + target.port)));
		});
		socket.once('error', callback);
	}

	function attempt() {
		getTargets(process.env.MONGO_URL, function(err, targets) {
			if (err) {
				console.error(err.message);
				return setTimeout(attempt, 1000);
			}
			let pending = targets.length;
			let connected = false;
			let lastError;
			targets.forEach(function(target) {
				canConnect(target, function(err) {
					if (connected) {
						return;
					}
					if (!err) {
						connected = true;
						console.log('Successfully connected to MongoDB');
						process.exit(0);
					}
					lastError = err;
					pending -= 1;
					if (pending === 0) {
						console.error(lastError.message);
						setTimeout(attempt, 1000);
					}
				});
			});
		});
	}

	attempt();
	EOJS
fi
