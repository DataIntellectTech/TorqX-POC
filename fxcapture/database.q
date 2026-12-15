/ tickerplant schema: time is stamped by the tickerplant on arrival, exchtime by the feed's exchange
trade:([]time:`timestamp$();sym:`g#`symbol$();exchtime:`timestamp$();price:`float$();size:`long$())
quote:([]time:`timestamp$();sym:`g#`symbol$();exchtime:`timestamp$();bid:`float$();ask:`float$();bsize:`long$();asize:`long$())
